/* Copyright (C) 2026 Aleksandr Irganov
 * SPDX-License-Identifier: GPL-2.0-only
 *
 * Schild TCB -- Broadcom GENETv5 Ethernet driver (Raspberry Pi 4).
 *
 * Minimal TX/RX driver: the descriptor rings live in MMIO (GENET_RX_OFF /
 * GENET_TX_OFF), RX buffers are a 2 MiB DMA frame retyped from a RAM untyped
 * (256 descriptors x 2048 bytes).  The PHY is assumed linked at 1 Gbps RGMII
 * (the external GPHY on the Pi 4); no autonegotiation here -- the link speed
 * is programmed directly in UMAC_CMD + EXT_RGMII_OOB_CTRL.
 */
#include "genet.h"

/* Folder-exchange Phase 2: the downloaded tar is stored in the 22 MiB buffer the
 * root mapped into this child's VSpace at TAR_BUF_VA (11 x 2 MiB large pages,
 * CPU-only, Normal cacheable -- no DMA, so no cache maintenance).  Must match
 * TAR_BUF_VA/TAR_PAGES in sel4_mmio.c. */
#define TAR_BUF_VA   0x2000000
#define TAR_BUF_SIZE (11 * 2 * 1024 * 1024)   /* 22 MiB */
#define TAR_BUF      ((volatile u8 *)TAR_BUF_VA)

/* Provided by sel4_mmio.c: map a device untyped, and carve a 2 MiB RAM frame. */
u64 schild_map_mmio_4k(u64 phys, u64 vaddr);
u64 alloc_dma_2m(u64 vaddr, u64 cached);
u64 page_clean(u64 start, u64 end);
u64 page_invalidate(u64 start, u64 end);
void schild_set_dma_cap(u64 cap);
void schild_set_ipc_buf(u64 va);
void schild_set_label_shift(u64 v);
void schild_save_genet_caps(void);
/* Ada/SPARK parser wrappers (Schild_Net_Core_C) — GENET-HLR-10. */
extern int schild_parse_dhcp_offer(const u8 *frame, int len, u8 *yiaddr);
extern int schild_parse_dns_reply(const u8 *frame, int len, u8 *ip);
extern int schild_parse_tcp(const u8 *frame, int len, u32 *seq, u32 *ack, u8 *flags, int *dlen, int *payload_off);
/* Ada/SPARK SHA-256 (Schild_HMAC_SHA256.SHA256, FIPS 180-4) — GENET-HLR-13. */
extern void schild_sha256(const void *data, int len, unsigned long long hash[4]);

/* Provided by sel4_mmio.c (root-side IRQ path): bind GENET_IRQ to a seL4
 * notification + launch the waiter thread; genet_irq_poll blocks until the
 * waiter signals that a GENET RX IRQ was delivered. */
int  genet_irq_setup(void);
u32  genet_irq_poll(void);
int  schild_genet_irq_setup(void);   /* child-side IRQ path (own CSpace) */
int  genet_timer_irq_setup(void);    /* GENET-TIMER-1: PPI 30 -> ntfn + waiter */
u32  genet_timer_poll(void);         /* GENET-TIMER-1: block until the timer IRQ */
extern int genet_timer_ready;        /* 1 = timer IRQ bound (udelay may sleep) */
void genet_timer_fired_clear(void);  /* GENET-TIMER-1: clear the deadline flag */
int  genet_timer_fired_get(void);    /* GENET-TIMER-1: read the deadline flag */

/* PHY bring-up mode:
 *   0 = takeover (the working state: do not touch the PHY, use the bootloader's
 *       link — U-Boot's BOOTP/TFTP already brought it up, and the RXC is a
 *       one-shot that does NOT survive a second autoneg restart / soft-reset)
 *   1 = re-init "from scratch" (experiments failed: every variant of autoneg
 *       restart + RGMII re-apply left the RX dead — see §5a of the debug notes) */
#define GENET_PHY_REINIT 0

static volatile u8 *mac;          /* GENET MMIO base (mapped) */
static volatile u8 *rx_bufs;      /* RX DMA buffers (VA) */
static u64 rx_bufs_pa;            /* RX DMA buffers (PA) */
static volatile u8 *tx_buf;       /* TX scratch (VA, inside the 2 MiB DMA frame) */
static u64 tx_buf_pa;             /* TX scratch (PA) */

static int tx_index;
static int rx_index;
static u32 rx_c_index;

/* Real Raspberry Pi 4 MAC (the RX filter must match it). */
static const u8 pi_mac[6] = { 0x88, 0xa2, 0x9e, 0xd0, 0x99, 0x79 };

static inline u32 rd(u32 off) { return ((volatile u32 *)mac)[off / 4]; }
static inline void wr(u32 off, u32 v) { ((volatile u32 *)mac)[off / 4] = v; }

/* IRQ0 service (defined below); forward-declared for genet_init. */
void genet_irq_enable_rx(void);
u32 genet_irq_ack(void);
void genet_timer_set(u32 us);       /* defined below; used by udelay */

/* Debug console (defined below); forward-declared for the timer test. */
static void put_str(const char *s);

/* ARM generic timer: the seL4 kernel is built with KernelArmExportPCNTUser=ON,
 * so EL0 can read CNTPCT_EL0 / CNTFRQ_EL0 (check_export_arch_timer sets
 * CNTKCTL_EL1.EL0PCTEN). */
static inline u64 timer_read(void)
{
    u64 v;
    __asm__ volatile("mrs %0, cntpct_el0" : "=r"(v));
    return v;
}

static void udelay(u32 us)
{
    static u32 freq;              /* cached CNTFRQ_EL0 (Hz) */
    u64 start, target;

    /* GENET-TIMER-1: if the timer IRQ is bound (root), sleep instead of
     * busy-spinning; the child (no timer IRQ) keeps the calibrated spin. */
    if (genet_timer_ready) {
        genet_timer_set(us);
        (void)genet_timer_poll();
        return;
    }

    if (freq == 0)
        __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(freq));

    start = timer_read();
    target = start + (u64)us * freq / 1000000ULL;
    while (timer_read() < target)
        ;                         /* calibrated hardware wait */
}

static u32 mdio_read(u32 phy, u32 reg)
{
    u32 i, v;
    wr(MDIO_CMD, MDIO_RD |
       ((phy & MDIO_PMD_MASK) << MDIO_PMD_SHIFT) |
       ((reg & MDIO_REG_MASK) << MDIO_REG_SHIFT));
    wr(MDIO_CMD, rd(MDIO_CMD) | MDIO_START_BUSY);   /* start transaction */
    for (i = 0; i < 10000; i++) {
        v = rd(MDIO_CMD);
        if (!(v & MDIO_START_BUSY)) break;
    }
    return rd(MDIO_CMD) & 0xffff;
}

static void mdio_write(u32 phy, u32 reg, u32 val)
{
    u32 i, v;
    wr(MDIO_CMD, MDIO_WR |
       ((phy & MDIO_PMD_MASK) << MDIO_PMD_SHIFT) |
       ((reg & MDIO_REG_MASK) << MDIO_REG_SHIFT) | (val & 0xffff));
    wr(MDIO_CMD, rd(MDIO_CMD) | MDIO_START_BUSY);   /* start transaction */
    for (i = 0; i < 10000; i++) {
        v = rd(MDIO_CMD);
        if (!(v & MDIO_START_BUSY)) break;
    }
}

/* Bring up the GENET250 reference clock (CPRMAN) and power up the GENET block +
 * external GPHY, mirroring Linux bcmgenet_power_up(GENET_POWER_PASSIVE) and
 * bcmgenet_phy_power_set().  The DLL generates the RGMII TX clock. */
static void genet_clock_check(void)
{
    volatile u32 *cm = (volatile u32 *)schild_map_mmio_4k(CM_BLOCK_BASE, 0x510000ULL);
    u32 ctl = cm ? cm[CM_GENET250CTL_OFF / 4] : 0;

    /* EXT_EXT_PWR_MGMT: the firmware left the GENET powered-down (DLL/BIAS/
     * IDDQ_GLBL_PWR/PHY_* power-down bits set). */
    {
        u32 pwr = rd(EXT_EXT_PWR_MGMT);
        pwr &= ~(EXT_PWR_DOWN_DLL | EXT_PWR_DOWN_BIAS | EXT_ENERGY_DET_MASK);
        pwr &= ~(EXT_PWR_DOWN_PHY_EN | EXT_PWR_DOWN_PHY_RD | EXT_PWR_DOWN_PHY_SD |
                 EXT_PWR_DOWN_PHY_RX | EXT_PWR_DOWN_PHY_TX | EXT_IDDQ_GLBL_PWR);
        pwr |= EXT_PHY_RESET;
        wr(EXT_EXT_PWR_MGMT, pwr);
        udelay(1000);            /* mdelay(1) while the external PHY is held in reset */
        pwr &= ~EXT_PHY_RESET;
        wr(EXT_EXT_PWR_MGMT, pwr);
    }

    /* EXT_GPHY_CTRL: power up the external GPHY (BCM54210E) and enable its
     * 25 MHz clock (Linux bcmgenet_phy_power_set()). */
    {
        u32 gphy = rd(EXT_GPHY_CTRL);
        gphy &= ~EXT_CK25_DIS;
        wr(EXT_GPHY_CTRL, gphy);
        udelay(1000);
        gphy &= ~(EXT_CFG_IDDQ_BIAS | EXT_CFG_PWR_DOWN | EXT_CFG_IDDQ_GLOBAL_PWR);
        gphy |= EXT_GPHY_RESET;
        wr(EXT_GPHY_CTRL, gphy);
        udelay(1000);
        gphy &= ~EXT_GPHY_RESET;
        wr(EXT_GPHY_CTRL, gphy);
        udelay(60);
    }

    if (cm && !(ctl & CM_ENABLE)) {
        u32 v = (ctl & ~CM_KILL) | CM_ENABLE;
        cm[CM_GENET250CTL_OFF / 4] = CM_PASSWD | v;
    }
}

/* Configure the BCM54210E PHY for RGMII (Pi 4 = "rgmii-rxid": PHY supplies the
 * RX skew, the GENET MAC supplies the TX delay).  Mirrors Linux
 * bcm54xx_config_clock_delay + bcm54xx_phydsp_config + bcm54xx_adjust_rxrefclk.
 * Shadow-register access: ACR (MII 0x18, auxctl shadow 0x00-0x07) and SHD
 * (MII 0x1c, shadow 0x00-0x1f).
 *
 * NOTE: intentionally UNUSED in the current bring-up — re-initialising the PHY
 * (BMCR soft-reset OR autoneg restart, with or without these shadow writes)
 * breaks the RXC output and RX dies.  The driver takes over U-Boot's already-
 * up link instead (see genet_init).  Kept for the follow-up "proper PHY
 * re-init" work. */
static void genet_phy_rgmii_config(void)
{
    u32 v;

    /* RGMII RX skew: SET RGMII_SKEW_EN in the MISC auxctl shadow (0x07). */
    mdio_write(1, 0x18, 0x0007 | (0x07 << 12));   /* select MISC for read */
    v = mdio_read(1, 0x18);
    v |= 0x8000;   /* MISC WREN */
    v |= 0x0100;   /* RGMII_SKEW_EN */
    mdio_write(1, 0x18, 0x07 | v);

    /* RGMII TX delay: CLEAR GTXCLK_EN (shadow 0x03, MAC supplies the delay). */
    mdio_write(1, 0x1c, (0x03 & 0x1f) << 10);
    v = mdio_read(1, 0x1c) & 0x3ff;
    v &= ~0x0200;
    mdio_write(1, 0x1c, 0x8000 | ((0x03 & 0x1f) << 10) | v);

    /* PHY DSP: SMDSP clock + TX amplitude (AUXCTL shadow 0x00). */
    mdio_write(1, 0x18, 0x0C00);   /* SMDSP_ENA(0x0800) | TX_6DB(0x0400) */
    mdio_write(1, 0x18, 0x0400);   /* TX_6DB only */

    /* Power (Linux bcm54xx_adjust_rxrefclk for BCM54210E with
     * PHY_BRCM_AUTO_PWRDWN_ENABLE | PHY_BRCM_DIS_TXCRXC_NOENRGY):
     *   SCR3: DLLAPD_DIS = 0, RXCTXC_DIS = 1;  APD: APD_EN = 1. */
    mdio_write(1, 0x1c, (0x05 & 0x1f) << 10);
    v = mdio_read(1, 0x1c) & 0x3ff;
    v &= ~0x0002;   /* SCR3_DLLAPD_DIS = 0 */
    v |= 0x0100;    /* SCR3_RXCTXC_DIS = 1 */
    mdio_write(1, 0x1c, 0x8000 | ((0x05 & 0x1f) << 10) | v);

    mdio_write(1, 0x1c, (0x0a & 0x1f) << 10);
    v = mdio_read(1, 0x1c) & 0x3ff;
    v |= 0x0020;   /* APD_EN = 1 */
    mdio_write(1, 0x1c, 0x8000 | ((0x0a & 0x1f) << 10) | v);
}

/* Map the GENET (0x7d580000) + carve the DMA frame.  Returns 1 on success. */
static int genet_mac_setup(const u8 *hwaddr);

/* Root-side device init: map the MMIO, power up, carve the DMA frame, and
 * write the DMA physical base into the TX scratch's first word (the child
 * reads it).  The child does genet_mac_setup in its own VSpace. */
int genet_init_device(void)
{
    static int inited;
    u64 va;

    if (inited) return 1;   /* idempotent: already mapped + DMA allocated */

    va = schild_map_mmio_4k(0xfd580000ULL, 0x500000ULL);
    if (va == 0) return 0;
    mac = (volatile u8 *)va;
    schild_save_genet_caps();   /* save the GENET caps before the CLKGEN map */

    genet_clock_check();

    rx_bufs_pa = alloc_dma_2m(0x800000ULL, 1 /* Normal cacheable, GENET-LLR-8.1 */);
    if (rx_bufs_pa == 0) return 0;
    rx_bufs = (u8 *)0x800000ULL;
    tx_buf_pa = rx_bufs_pa + RX_TOTAL_BUFSIZE;
    tx_buf = rx_bufs + RX_TOTAL_BUFSIZE;
    tx_index = 0;
    rx_index = 0;

    *(volatile u64 *)(rx_bufs + RX_TOTAL_BUFSIZE) = rx_bufs_pa;
    /* GENET-LLR-8.1: clean the handoff word to DRAM before the frame is unmapped
     * from the root VSpace and remapped into the child — seL4 ARMPageUnmap clears
     * the PTE + TLB but not the D-cache, so a dirty write-back line here would be
     * lost (same class as the ELF-loader I-cache gotcha). */
    page_clean((u64)tx_buf, (u64)tx_buf + 8);
    inited = 1;
    return 1;
}

int genet_init(const u8 *hwaddr)
{
    if (!genet_init_device()) return -2;
    return genet_mac_setup(hwaddr);
}

/* MAC-side setup (RBUF flush, UMAC reset, rings, PHY link, RGMII, TX/RX) —
 * runs in whichever VSpace owns `mac`/`rx_bufs` (the root maps them). */
static int genet_mac_setup(const u8 *hwaddr)
{
    u32 lo, hi, i, dma_ctrl;

    /* RBUF flush toggle (U-Boot bcmgenet_umac_reset). */
    wr(SYS_RBUF_FLUSH_CTRL, rd(SYS_RBUF_FLUSH_CTRL) | 2);
    udelay(10);
    wr(SYS_RBUF_FLUSH_CTRL, rd(SYS_RBUF_FLUSH_CTRL) & ~2u);
    udelay(10);
    wr(SYS_RBUF_FLUSH_CTRL, 0);
    udelay(10);

    /* UMAC reset (SW reset + loopback, then clear). */
    wr(UMAC_CMD, 0);
    wr(UMAC_CMD, CMD_SW_RESET | CMD_LCL_LOOP_EN);
    udelay(2);
    wr(UMAC_CMD, 0);

    /* Clear TX/RX counters. */
    wr(UMAC_MIB_CTRL, MIB_RESET_RX | MIB_RESET_TX | MIB_RESET_RUNT);
    wr(UMAC_MIB_CTRL, 0);

    wr(UMAC_MAX_FRAME_LEN, ENET_MAX_MTU_SIZE);

    /* RX buffer: 64-byte status block + 2-byte align (GENETv3+ layout, as in
     * Linux bcmgenet: RBUF_ALIGN_2B | RBUF_64B_EN).  The frame data then
     * starts at +66 (64-byte status_64 + 2-byte pad); the frame length lives
     * in status_64.length_status, not the DMA descriptor. */
    wr(RBUF_CTRL, rd(RBUF_CTRL) | RBUF_ALIGN_2B | RBUF_64B_EN);
    wr(RBUF_TBUF_SIZE_CTRL, 1);

    /* MAC address. */
    lo = ((u32)hwaddr[0] << 24) | ((u32)hwaddr[1] << 16) |
         ((u32)hwaddr[2] << 8)  |  (u32)hwaddr[3];
    hi = ((u32)hwaddr[4] << 8)  |  (u32)hwaddr[5];
    wr(UMAC_MAC0, lo);
    wr(UMAC_MAC1, hi);

    /* Program the MAC destination filter: broadcast + our MAC, then enable
     * those two filters (GENMASK(16,15), as in Linux bcmgenet_set_rx_mode).
     * Without it the UMAC drops broadcast frames, so the DHCP OFFER never
     * reaches the driver. */
    wr(UMAC_MDF_ADDR + 0,  0xff << 8 | 0xff);
    wr(UMAC_MDF_ADDR + 4,  0xffu << 24 | 0xffu << 16 | 0xffu << 8 | 0xffu);
    wr(UMAC_MDF_ADDR + 8,  (u32)hwaddr[0] << 8 | hwaddr[1]);
    wr(UMAC_MDF_ADDR + 12, (u32)hwaddr[2] << 24 | (u32)hwaddr[3] << 16 |
                           (u32)hwaddr[4] << 8 | hwaddr[5]);
    wr(UMAC_MDF_CTRL, 0x18000);   /* GENMASK(16,15): broadcast + unicast */

    /* Disable the HFB (Hardware Filter Block): the boot ROM / U-Boot may leave
     * an IPv4 flow filter that drops non-TFTP frames (e.g. the DHCP OFFER),
     * while ARP (0x0806) passes through unfiltered. */
    wr(HFB_CTRL, 0);
    wr(HFB_FLT_ENABLE_V3PLUS, 0);
    wr(HFB_FLT_ENABLE_V3PLUS + 4, 0);

    /* GPHY port mode (EXT_RGMII_OOB_CTRL is set after PHY link-up below). */
    wr(SYS_PORT_CTRL, PORT_MODE_EXT_GPHY);

    /* Disable DMA, flush TX. */
    wr(TDMA_REG_BASE + DMA_CTRL, 0);
    wr(RDMA_REG_BASE + DMA_CTRL, 0);
    wr(UMAC_TX_FLUSH, 1);
    udelay(10);
    wr(UMAC_TX_FLUSH, 0);

    /* RX ring. */
    wr(RDMA_REG_BASE + DMA_SCB_BURST_SIZE, DMA_MAX_BURST_LENGTH);
    wr(RDMA_RING_REG_BASE + DMA_START_ADDR, 0);
    wr(RDMA_WRITE_PTR, 0);
    wr(RDMA_READ_PTR, 0);
    wr(RDMA_RING_REG_BASE + DMA_END_ADDR, RX_DESCS * DMA_DESC_SIZE / 4 - 1);
    /* Linux-style reset: drive both producer and consumer from 0 so the DMA
     * and driver agree on descriptor slot 0 (the read-only CONS otherwise
     * points at U-Boot's stale descriptors). */
    wr(RDMA_PROD_INDEX, 0);
    wr(RDMA_CONS_INDEX, 0);
    rx_c_index = 0;
    rx_index = 0;
    wr(RDMA_RING_REG_BASE + DMA_RING_BUF_SIZE,
       (RX_DESCS << DMA_RING_SIZE_SHIFT) | RX_BUF_LENGTH);
    wr(RDMA_XON_XOFF_THRESH, DMA_FC_THRESH_VALUE);
    wr(RDMA_REG_BASE + DMA_RING_CFG, 1 << DEFAULT_Q);

    /* RX descriptors: OWN + buffer address. */
    for (i = 0; i < RX_DESCS; i++) {
        u64 pa = rx_bufs_pa + (u64)i * RX_BUF_LENGTH;
        u32 off = GENET_RX_OFF + i * DMA_DESC_SIZE;
        u32 len_stat = (RX_BUF_LENGTH << DMA_BUFLENGTH_SHIFT) | DMA_OWN;
        wr(off + DMA_DESC_ADDRESS_LO, (u32)(pa & 0xffffffff));
        wr(off + DMA_DESC_ADDRESS_HI, (u32)(pa >> 32));
        wr(off + DMA_DESC_LENGTH_STATUS, len_stat);
    }

    /* TX ring. */
    wr(TDMA_REG_BASE + DMA_SCB_BURST_SIZE, DMA_MAX_BURST_LENGTH);
    wr(TDMA_RING_REG_BASE + DMA_START_ADDR, 0);
    wr(TDMA_READ_PTR, 0);
    wr(TDMA_WRITE_PTR, 0);
    wr(TDMA_RING_REG_BASE + DMA_END_ADDR, TX_DESCS * DMA_DESC_SIZE / 4 - 1);
    /* Linux-style reset (same as RX): start producer/consumer at 0. */
    wr(TDMA_PROD_INDEX, 0);
    wr(TDMA_CONS_INDEX, 0);
    tx_index = 0;
    wr(TDMA_RING_REG_BASE + DMA_MBUF_DONE_THRESH, 0x1);
    wr(TDMA_FLOW_PERIOD, 0);
    wr(TDMA_RING_REG_BASE + DMA_RING_BUF_SIZE,
       (TX_DESCS << DMA_RING_SIZE_SHIFT) | RX_BUF_LENGTH);
    wr(TDMA_REG_BASE + DMA_RING_CFG, 1 << DEFAULT_Q);

    /* Enable RX/TX DMA. */
    dma_ctrl = (1 << (DEFAULT_Q + DMA_RING_BUF_EN_SHIFT)) | DMA_EN;
    wr(TDMA_REG_BASE + DMA_CTRL, dma_ctrl);
    wr(RDMA_REG_BASE + DMA_CTRL, rd(RDMA_REG_BASE + DMA_CTRL) | dma_ctrl);

#if GENET_PHY_REINIT
    /* From-scratch (Э4 only): genphy autoneg, then an RMT_LOOP pulse. */
    mdio_write(1, 0x04 /* MII_ADVERTISE */, 0x01e1 /* 10/100 full/half + CSMA */);
    mdio_write(1, 0x09 /* MII_CTRL1000 */, 0x0200 /* advertise 1000Full */);
    mdio_write(1, 0x00 /* BMCR */, mdio_read(1, 0x00) | 0x1200 /* ANENABLE|ANRESTART */);
    for (i = 0; i < 200000; i++) {   /* ~4 s */
        if (mdio_read(1, 0x01 /* BMSR */) & 0x0004 /* LSTATUS */) break;
        udelay(20);
    }
    if (!(mdio_read(1, 0x01 /* BMSR */) & 0x0004 /* LSTATUS */))
        return -4;   /* link did not come up from the autoneg */
    /* RMT_LOOP pulse (Э4): re-sync the UMAC RX with the PHY RXC. */
    wr(UMAC_CMD, rd(UMAC_CMD) | CMD_RMT_LOOP_EN);
    udelay(100000);   /* 100 ms */
    wr(UMAC_CMD, rd(UMAC_CMD) & ~CMD_RMT_LOOP_EN);
#else
    /* Takeover: U-Boot's BOOTP/TFTP already brought the PHY link up (1000Base-T)
     * and the RXC output is running.  Do NOT reset or re-autoneg the PHY — an
     * autoneg restart (ANRESTART, with or without BMCR soft-reset or RGMII
     * shadow writes) breaks the RXC output and RX dies.  Just read link status. */
    if (!(mdio_read(1, 0x01 /* BMSR */) & 0x0004 /* LSTATUS */))
        return -3;   /* no link — PHY was not brought up by the bootloader */
#endif

    /* RGMII: enable + link + ID_MODE_DIS (after PHY link-up, like U-Boot).
     * READ-MODIFY-WRITE: the firmware pre-sets RGMII_OOB_CNTL (bits 20..23 = 0xf)
     * which gate the RGMII TX path; a full write here would clear them and kill
     * the TX output. */
    wr(EXT_RGMII_OOB_CTRL, rd(EXT_RGMII_OOB_CTRL) | RGMII_LINK | RGMII_MODE_EN | ID_MODE_DIS);

    /* 1 Gbps + TX/RX enable.  The MAC destination filter (UMAC_MDF_CTRL) is
     * cleared below so the UMAC accepts unicast + broadcast + multicast. */
    wr(UMAC_CMD, UMAC_SPEED_1000 << CMD_SPEED_SHIFT);
    wr(UMAC_CMD, rd(UMAC_CMD) | CMD_TX_EN | CMD_RX_EN);

    return 1;
}

/* Transmit one Ethernet frame.  Returns 0 on success. */
int genet_send(const u8 *frame, u32 len)
{
    u32 desc = GENET_TX_OFF + tx_index * DMA_DESC_SIZE;
    u32 len_stat, prod, cons;
    int tries = 100000;
    u32 i;

    if (len > 1500) return -1;

    for (i = 0; i < len; i++) tx_buf[i] = frame[i];
    if (len < 60) { /* Ethernet min frame (excl. CRC) — pad the runt */
        for (i = len; i < 60; i++) tx_buf[i] = 0;
        len = 60;
    }
    /* GENET-LLR-8.1: flush the TX frame to DRAM (dc civac) before the descriptor
     * + producer-index kick tell the non-coherent GENET to read it.  Cover the
     * full `len` (the old fixed 64 bytes would under-clean a >64-byte frame). */
    page_clean((u64)tx_buf, (u64)tx_buf + len);

    len_stat = (len << DMA_BUFLENGTH_SHIFT) | (0x3F << DMA_TX_QTAG_SHIFT) |
               DMA_TX_APPEND_CRC | DMA_SOP | DMA_EOP;

    wr(desc + DMA_DESC_ADDRESS_LO, (u32)(tx_buf_pa & 0xffffffff));
    wr(desc + DMA_DESC_ADDRESS_HI, (u32)(tx_buf_pa >> 32));
    wr(desc + DMA_DESC_LENGTH_STATUS, len_stat);

    tx_index = (tx_index + 1) % TX_DESCS;
    prod = rd(TDMA_PROD_INDEX);
    __asm__ volatile("dsb sy");
    wr(TDMA_PROD_INDEX, prod + 1);

    do {
        cons = rd(TDMA_CONS_INDEX);
    } while ((cons & 0xffff) < prod + 1 && --tries);

    return tries ? 0 : -2;
}

/* Poll for one received frame; copy it into `out`, return length (0 = none). */
int genet_recv(u8 *out)
{
    u32 desc = GENET_RX_OFF + rx_index * DMA_DESC_SIZE;
    u32 prod = rd(RDMA_PROD_INDEX);
    u32 addr_lo;
    u32 i;
    const u8 *src;

    if (prod == rx_c_index) return 0;

    /* GENET-LLR-8.1: the non-coherent GENET wrote this RX buffer straight to
     * DRAM; drop the stale D-cache line before the CPU reads it. */
    page_invalidate((u64)rx_bufs + rx_index * RX_BUF_LENGTH,
                    (u64)rx_bufs + rx_index * RX_BUF_LENGTH + RX_BUF_LENGTH);

    addr_lo = rd(desc + DMA_DESC_ADDRESS_LO);
    src = rx_bufs + (addr_lo - (u32)(rx_bufs_pa & 0xffffffff)) + RX_BUF_OFFSET;
    {
        /* The frame length lives in the 64-byte status_64 block at the start
         * of the RX buffer (status_64.length_status), not in the DMA
         * descriptor.  GENET-LLR-8.1: the non-coherent GENET wrote this block
         * straight to DRAM, so it was already invalidated above. */
        u32 length_status = ((volatile u32 *)(src - RX_BUF_OFFSET))[0];
        u32 length = (length_status >> DMA_BUFLENGTH_SHIFT) & DMA_BUFLENGTH_MASK;
        u32 n = length - RX_BUF_OFFSET;
        for (i = 0; i < n; i++) out[i] = src[i];

        /* Recycle: advance consumer index + descriptor pointer. */
        rx_c_index = (rx_c_index + 1) & 0xffff;
        wr(RDMA_CONS_INDEX, rx_c_index);
        rx_index = (rx_index + 1) % RX_DESCS;
        return (int)n;
    }
}

/* Enable the RX "buffer done" interrupt on the default Rx queue (ring 16).
 * DMA_MBUF_DONE_THRESH is the number of completed buffers before the IRQ
 * fires (1 = every buffer).  INTRL2_CPU_MASK_CLEAR clears the mask bit for
 * UMAC_IRQ_RXDMA_DONE (the per-ring "done" mask is active-low). */
void genet_irq_enable_rx(void)
{
    wr(RDMA_RING_REG_BASE + DMA_MBUF_DONE_THRESH, 1);
    wr(INTRL2_CPU_MASK_CLEAR, UMAC_IRQ_RXDMA_DONE);
}

/* Acknowledge + clear pending GENET IRQ0 interrupts; returns the pending
 * status so the caller can drain the matching rings. */
u32 genet_irq_ack(void)
{
    u32 status = rd(INTRL2_CPU_STAT) & ~rd(INTRL2_CPU_MASK_STATUS);
    if (status)
        wr(INTRL2_CPU_CLEAR, status);
    return status;
}

/* ARM generic timer (physical, PPI 30): fire an IRQ after `us` microseconds.
 * The seL4 kernel is built with KernelArmExportPTMRUser=ON, so EL0 can write
 * CNTP_TVAL_EL0 / CNTP_CTL_EL0 (check_export_arch_timer sets EL0PTEN). */
void genet_timer_set(u32 us)
{
    static u32 freq;              /* cached CNTFRQ_EL0 (Hz) */
    u64 ticks;

    if (freq == 0)
        __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(freq));
    ticks = (u64)us * freq / 1000000ULL;

    __asm__ volatile("msr cntp_tval_el0, %0" : : "r"((u32)ticks));
    __asm__ volatile("msr cntp_ctl_el0, %0" : : "r"(1ULL));   /* ENABLE */
}

/* Acknowledge the physical timer IRQ (disable it; the next genet_timer_set
 * re-arms and re-enables). */
void genet_timer_ack(void)
{
    __asm__ volatile("msr cntp_ctl_el0, %0" : : "r"(0ULL));   /* disable */
}

/* GENET-TIMER-1: fire the ARM generic timer and block on its IRQ (PPI 30),
 * validating CNTP_TVAL/CTL + seL4 IRQ 30 -> notification -> waiter. */
int genet_timer_test(void)
{
    /* The device init maps the MMIO (which sets the seL4 IPC buffer + the slot
     * allocator) and allocates the 2 MiB DMA frame the waiter stack lives in. */
    if (!genet_init_device()) { put_str("timer: dev init failed\n"); return 0; }
    if (!genet_timer_irq_setup()) { put_str("timer: setup failed\n"); return 0; }
    put_str("timer: armed\n");
    genet_timer_set(100000);   /* 100 ms */
    (void)genet_timer_poll();
    put_str("timer: fired\n");
    return 1;
}

/* 1 = the root task bound GENET_IRQ (genet_irq_setup succeeded), so RX waits
 * block on the seL4 notification; 0 = busy-poll (the child, and any context
 * without the IRQ path). */
static int genet_irq_mode;

/* Wait for one RX frame.  IRQ mode blocks on the GENET IRQ notification (the
 * waiter acks the GIC + clears the GENET status before signalling); poll mode
 * just calls genet_recv.  Returns the frame length, 0 if none (poll mode). */
static int genet_recv_wait(u8 *pkt)
{
    int n = genet_recv(pkt);
    while (genet_irq_mode && n == 0) {
        /* GENET-TIMER-1: arm a deadline (root only); genet_irq_poll returns on
         * the GENET RX IRQ or the timer IRQ (both signal the main notification).
         * The child has no timer IRQ, so it blocks on the GENET IRQ alone. */
        if (genet_timer_ready) {
            genet_timer_fired_clear();
            genet_timer_set(2000000);   /* 2 s deadline */
        }
        (void)genet_irq_poll();
        n = genet_recv(pkt);
        if (n == 0 && genet_timer_fired_get()) break;   /* the deadline */
    }
    return n;
}

/* Self-test: init the GENET with a fixed MAC; return 1 on success. */
int genet_self_test(void)
{
    static const u8 m[6] = { 0x52, 0x54, 0x00, 0x12, 0x34, 0x56 };
    return genet_init(m);
}

/* RFC 1071 internet checksum (1's complement of the 16-bit one's-complement
 * sum of big-endian 16-bit words over buf[0..len). */
static u16 internet_checksum(const u8 *buf, int len)
{
    u32 sum = 0;
    int i;
    for (i = 0; i + 1 < len; i += 2)
        sum += ((u32)buf[i] << 8) | buf[i + 1];
    if (len & 1)
        sum += (u32)buf[len - 1] << 8;
    while (sum >> 16)
        sum = (sum & 0xffff) + (sum >> 16);
    return (u16)~sum;
}

/* Minimal ARP + ICMP echo test (192.168.4.2 -> 192.168.4.1, the host laptop).
 * Returns: 1 = init failed, 2 = no ARP reply, 3 = no ICMP reply, 0 = OK. */
int genet_arp_icmp_test(void)
{
    /* Use the REAL Pi MAC so the RX filter matches the laptop's ARP reply
     * (which targets the MAC the UMAC put on the wire). */
    u8 pkt[64];
    int i, n;

    {
        int r = genet_init(pi_mac);
        if (r < 0) return (r == -1) ? 4 : 5;   /* 4=MMIO map, 5=DMA alloc */
    }

    /* --- ARP who-has 192.168.4.1 (broadcast) --- */
    pkt[0] = 0xff; pkt[1] = 0xff; pkt[2] = 0xff; pkt[3] = 0xff; pkt[4] = 0xff; pkt[5] = 0xff;
    for (i = 0; i < 6; i++) pkt[6 + i] = pi_mac[i];
    pkt[12] = 0x08; pkt[13] = 0x06;            /* EtherType ARP */
    pkt[14] = 0x00; pkt[15] = 0x01;            /* htype 1 */
    pkt[16] = 0x08; pkt[17] = 0x00;            /* ptype 0x0800 */
    pkt[18] = 0x06; pkt[19] = 0x04;            /* hlen 6, plen 4 */
    pkt[20] = 0x00; pkt[21] = 0x01;            /* op 1 (request) */
    for (i = 0; i < 6; i++) pkt[22 + i] = pi_mac[i];       /* sender MAC */
    pkt[28] = 192; pkt[29] = 168; pkt[30] = 4; pkt[31] = 2;   /* sender IP */
    for (i = 0; i < 6; i++) pkt[32 + i] = 0x00;             /* target MAC */
    pkt[38] = 192; pkt[39] = 168; pkt[40] = 4; pkt[41] = 1;   /* target IP */

    /* Local loopback: quick TX->RX round-trip self-check inside the MAC. */
    wr(UMAC_CMD, rd(UMAC_CMD) | CMD_LCL_LOOP_EN);
    genet_send(pkt, 42);
    for (n = 0, i = 0; i < 100000 && n == 0; i++) n = genet_recv(pkt);
    wr(UMAC_CMD, rd(UMAC_CMD) & ~CMD_LCL_LOOP_EN);

    if (genet_send(pkt, 42) != 0) return 6;

    for (n = 0, i = 0; i < 100000 && n == 0; i++) n = genet_recv(pkt);
    if (n == 0 || pkt[21] != 0x02) return 2;    /* no ARP reply */

    /* --- ICMP echo to 192.168.4.1 --- */
    for (i = 0; i < 6; i++) pkt[i] = pkt[22 + i];   /* dst = gw MAC */
    for (i = 0; i < 6; i++) pkt[6 + i] = pi_mac[i];
    pkt[12] = 0x08; pkt[13] = 0x00;            /* EtherType IPv4 */
    pkt[14] = 0x45; pkt[15] = 0x00; pkt[16] = 0x00; pkt[17] = 0x1c;
    pkt[18] = 0x00; pkt[19] = 0x00; pkt[20] = 0x00; pkt[21] = 0x00;
    pkt[22] = 0x40; pkt[23] = 0x01;            /* TTL 64, proto ICMP */
    pkt[24] = 0x00; pkt[25] = 0x00;            /* IP checksum (computed below) */
    pkt[26] = 192; pkt[27] = 168; pkt[28] = 4; pkt[29] = 2;
    pkt[30] = 192; pkt[31] = 168; pkt[32] = 4; pkt[33] = 1;
    pkt[34] = 0x08; pkt[35] = 0x00;            /* ICMP echo request */
    pkt[36] = 0x00; pkt[37] = 0x00;            /* ICMP checksum (computed below) */
    pkt[38] = 'p'; pkt[39] = 'i'; pkt[40] = 'n'; pkt[41] = 'g';
    {
        u16 ic = internet_checksum(&pkt[34], 8);
        pkt[36] = (u8)(ic >> 8); pkt[37] = (u8)(ic & 0xff);
        u16 ip = internet_checksum(&pkt[14], 20);
        pkt[24] = (u8)(ip >> 8); pkt[25] = (u8)(ip & 0xff);
    }
    genet_send(pkt, 42);

    for (n = 0, i = 0; i < 100000 && n == 0; i++) n = genet_recv(pkt);
    if (n == 0 || pkt[23] != 0x01 || pkt[34] != 0x00) return 3;

    return 0;
}

/* ---- DHCP DISCOVER/OFFER (ported from net_test.c, transport = GENET) ---- */

extern void schild_sel4_debug_putchar(char c);
static void put_ch(char c) { schild_sel4_debug_putchar(c); }
static void put_str(const char *s) { while (*s) put_ch(*s++); }
static void put_dec(u32 v)
{
    char buf[10];
    int i = 0;
    do {
        buf[i++] = (char)('0' + v % 10);
        v /= 10;
    } while (v);
    while (i > 0) put_ch(buf[--i]);
}

/* Print a 64-bit value as 16 lowercase hex digits (for the SHA-256 digest). */
static void put_hex64(u64 v)
{
    static const char hex[] = "0123456789abcdef";
    int i;
    for (i = 60; i >= 0; i -= 4)
        put_ch(hex[(v >> i) & 0xf]);
}

static void build_ipv4_genet(u8 *p, int total_len, int proto,
                             const u8 *src_ip, const u8 *dst_ip)
{
    int i; u16 c;
    p[0] = 0x45; p[1] = 0x00;
    p[2] = (u8)(total_len >> 8); p[3] = (u8)total_len;
    p[4] = 0x00; p[5] = 0x01;
    p[6] = 0x00; p[7] = 0x00;
    p[8] = 0x40; p[9] = (u8)proto;
    p[10] = 0x00; p[11] = 0x00;
    for (i = 0; i < 4; i++) p[12 + i] = src_ip[i];
    for (i = 0; i < 4; i++) p[16 + i] = dst_ip[i];
    c = internet_checksum(p, 20);
    p[10] = (u8)(c >> 8); p[11] = (u8)c;
}

static void build_udp_genet(u8 *p, u16 sport, u16 dport,
                            const u8 *src_ip, const u8 *dst_ip,
                            const u8 *payload, int plen)
{
    u32 sum = 0; u16 c; int i;
    p[0] = (u8)(sport >> 8); p[1] = (u8)sport;
    p[2] = (u8)(dport >> 8); p[3] = (u8)dport;
    p[4] = (u8)((8 + plen) >> 8); p[5] = (u8)(8 + plen);
    p[6] = 0x00; p[7] = 0x00;
    for (i = 0; i < plen; i++) p[8 + i] = payload[i];
    for (i = 0; i < 4; i += 2) sum += ((u32)src_ip[i] << 8) | src_ip[i + 1];
    for (i = 0; i < 4; i += 2) sum += ((u32)dst_ip[i] << 8) | dst_ip[i + 1];
    sum += 17;
    sum += 8 + plen;
    for (i = 0; i + 1 < 8 + plen; i += 2)
        sum += ((u32)p[i] << 8) | p[i + 1];
    if (i < 8 + plen) sum += (u32)p[i] << 8;
    while (sum >> 16) sum = (sum & 0xffff) + (sum >> 16);
    c = (u16)~sum;
    if (c == 0) c = 0xffff;
    p[6] = (u8)(c >> 8); p[7] = (u8)c;
}

static void build_dhcp_discover_genet(u8 *p, const u8 *mac)
{
    int i;
    for (i = 0; i < 300; i++) p[i] = 0x00;
    p[0] = 0x01; p[1] = 0x01; p[2] = 0x06;              /* BOOTREQUEST, ETH, 6 */
    p[4] = 0x12; p[5] = 0x34; p[6] = 0x56; p[7] = 0x78; /* xid */
    p[10] = 0x80;                                        /* flags = broadcast */
    for (i = 0; i < 6; i++) p[28 + i] = mac[i];          /* chaddr */
    p[236] = 0x63; p[237] = 0x82; p[238] = 0x53; p[239] = 0x63; /* cookie */
    p[240] = 53; p[241] = 1; p[242] = 1;                 /* msg type DISCOVER */
    p[243] = 255;                                        /* end */
}

static int parse_dhcp_offer_genet(const u8 *rxpkt, int len, u8 *offered_ip)
{
    return schild_parse_dhcp_offer(rxpkt, len, offered_ip);
}

int genet_dhcp_test(void)
{
    static const u8 zero_ip[4]  = { 0, 0, 0, 0 };
    static const u8 bcast_ip[4] = { 255, 255, 255, 255 };
    u8 pkt[2048];
    u8 offered[4];
    int i, n;

    {
        int r = genet_init(pi_mac);
        if (r < 0) return (r == -1) ? 4 : 5;
    }

    /* Ethernet + IPv4 + UDP + DHCP DISCOVER (broadcast). */
    for (i = 0; i < 6; i++) pkt[i] = 0xff;
    for (i = 0; i < 6; i++) pkt[6 + i] = pi_mac[i];
    pkt[12] = 0x08; pkt[13] = 0x00;
    build_dhcp_discover_genet(pkt + 14 + 20 + 8, pi_mac);
    build_udp_genet(pkt + 14 + 20, 68, 67, zero_ip, bcast_ip, pkt + 14 + 20 + 8, 300);
    build_ipv4_genet(pkt + 14, 20 + 8 + 300, 17, zero_ip, bcast_ip);

    genet_send(pkt, 14 + 20 + 8 + 300);

    for (n = 0, i = 0; i < 200000 && n == 0; i++) n = genet_recv(pkt);
    if (n == 0 || !parse_dhcp_offer_genet(pkt, n, offered)) {
        put_str("dhcp: no offer\n");
        return 2;
    }

    put_str("dhcp: offered IP = ");
    for (i = 0; i < 4; i++) {
        if (i) put_ch('.');
        put_dec(offered[i]);
    }
    put_str("\n");
    return 0;
}

/* ---- TCP client + HTTP GET (ported from net_test.c, transport = GENET) ---- */

static void build_tcp_genet(u8 *p, u16 sport, u16 dport, u32 seq, u32 ack, u8 flags,
                            const u8 *src_ip, const u8 *dst_ip,
                            const u8 *payload, int plen)
{
    u32 sum = 0; u16 c; int i;
    p[0] = (u8)(sport >> 8); p[1] = (u8)sport;
    p[2] = (u8)(dport >> 8); p[3] = (u8)dport;
    p[4] = (u8)(seq >> 24); p[5] = (u8)(seq >> 16);
    p[6] = (u8)(seq >> 8); p[7] = (u8)seq;
    p[8] = (u8)(ack >> 24); p[9] = (u8)(ack >> 16);
    p[10] = (u8)(ack >> 8); p[11] = (u8)ack;
    p[12] = 0x50; p[13] = flags;
    p[14] = 0x20; p[15] = 0x00;   /* window 8192 */
    p[16] = 0x00; p[17] = 0x00;
    p[18] = 0x00; p[19] = 0x00;
    for (i = 0; i < plen; i++) p[20 + i] = payload[i];
    for (i = 0; i < 4; i += 2) sum += ((u32)src_ip[i] << 8) | src_ip[i + 1];
    for (i = 0; i < 4; i += 2) sum += ((u32)dst_ip[i] << 8) | dst_ip[i + 1];
    sum += 6;
    sum += 20 + plen;
    for (i = 0; i + 1 < 20 + plen; i += 2)
        sum += ((u32)p[i] << 8) | p[i + 1];
    if (i < 20 + plen) sum += (u32)p[i] << 8;
    while (sum >> 16) sum = (sum & 0xffff) + (sum >> 16);
    c = (u16)~sum;
    p[16] = (u8)(c >> 8); p[17] = (u8)c;
}

static void build_tcp_frame_genet(u8 *pkt, const u8 *dst_mac,
                                  const u8 *src_ip, const u8 *dst_ip,
                                  u16 sport, u16 dport,
                                  u32 seq, u32 ack, u8 flags,
                                  const u8 *payload, int plen)
{
    int i;
    for (i = 0; i < 6; i++) pkt[i] = dst_mac[i];
    for (i = 0; i < 6; i++) pkt[6 + i] = pi_mac[i];
    pkt[12] = 0x08; pkt[13] = 0x00;
    build_tcp_genet(pkt + 14 + 20, sport, dport, seq, ack, flags, src_ip, dst_ip, payload, plen);
    build_ipv4_genet(pkt + 14, 20 + 20 + plen, 6, src_ip, dst_ip);
}

static int parse_tcp_genet(const u8 *rxpkt, int len, u32 *seq, u32 *ack, u8 *flags,
                           const u8 **payload, int *plen)
{
    int poff;
    if (!schild_parse_tcp(rxpkt, len, seq, ack, flags, plen, &poff)) return 0;
    *payload = rxpkt + poff;
    return 1;
}

static void print_http_body_genet(const u8 *p, int len)
{
    int i, j;
    for (i = 0; i + 3 < len; i++) {
        if (p[i] == '\r' && p[i+1] == '\n' && p[i+2] == '\r' && p[i+3] == '\n') {
            put_str("[body] ");
            for (j = i + 4; j < len; j++) put_ch((char)p[j]);
            put_str("\n");
            return;
        }
    }
}

/* ARP who-has `dst_ip` from `src_ip`. */
static void build_arp_genet(u8 *pkt, const u8 *mac, const u8 *src_ip, const u8 *dst_ip)
{
    int i;
    for (i = 0; i < 6; i++) pkt[i] = 0xff;
    for (i = 0; i < 6; i++) pkt[6 + i] = mac[i];
    pkt[12] = 0x08; pkt[13] = 0x06;
    pkt[14] = 0x00; pkt[15] = 0x01;
    pkt[16] = 0x08; pkt[17] = 0x00;
    pkt[18] = 0x06; pkt[19] = 0x04;
    pkt[20] = 0x00; pkt[21] = 0x01;
    for (i = 0; i < 6; i++) pkt[22 + i] = mac[i];
    for (i = 0; i < 4; i++) pkt[28 + i] = src_ip[i];
    for (i = 0; i < 6; i++) pkt[32 + i] = 0x00;
    for (i = 0; i < 4; i++) pkt[38 + i] = dst_ip[i];
}

/* Build an ARP reply to a who-has request (the request is in `pkt`). */
static void build_arp_reply_genet(u8 *pkt, const u8 *mac, const u8 *our_ip)
{
    u8 req_mac[6], req_ip[4];
    int j;
    for (j = 0; j < 6; j++) req_mac[j] = pkt[6 + j];   /* requester MAC */
    for (j = 0; j < 4; j++) req_ip[j] = pkt[28 + j];   /* requester IP */
    for (j = 0; j < 6; j++) pkt[j] = req_mac[j];       /* dst = requester */
    for (j = 0; j < 6; j++) pkt[6 + j] = mac[j];       /* src = ours */
    pkt[12] = 0x08; pkt[13] = 0x06;
    pkt[20] = 0x00; pkt[21] = 0x02;                    /* op = reply */
    for (j = 0; j < 6; j++) pkt[22 + j] = mac[j];      /* sender MAC */
    for (j = 0; j < 4; j++) pkt[28 + j] = our_ip[j];   /* sender IP */
    for (j = 0; j < 6; j++) pkt[32 + j] = req_mac[j];  /* target MAC */
    for (j = 0; j < 4; j++) pkt[38 + j] = req_ip[j];   /* target IP */
}

int genet_tcp_test(void)
{
    static const u8 pi_ip[4]   = { 192, 168, 4, 2 };
    static const u8 host_ip[4] = { 192, 168, 4, 1 };
    static const u8 http_get[18] = "GET / HTTP/1.0\r\n\r\n";
    const u32 isn = 0x12345678u;
    u32 server_isn = 0;
    u8 gw_mac[6];
    u8 pkt[2048];
    int i, n;

    {
        int r = genet_init(pi_mac);
        if (r < 0) return (r == -1) ? 4 : 5;
    }

    /* ARP 192.168.4.1 -> gw MAC. */
    build_arp_genet(pkt, pi_mac, pi_ip, host_ip);
    genet_send(pkt, 42);
    for (n = 0, i = 0; i < 100000 && n == 0; i++) n = genet_recv(pkt);
    if (n == 0 || pkt[21] != 0x02) { put_str("tcp: no ARP reply\n"); return 2; }
    for (i = 0; i < 6; i++) gw_mac[i] = pkt[22 + i];

    /* TCP SYN. */
    build_tcp_frame_genet(pkt, gw_mac, pi_ip, host_ip, 12345, 8080, isn, 0, 0x02, 0, 0);
    genet_send(pkt, 14 + 20 + 20);
    for (n = 0, i = 0; i < 100000 && n == 0; i++) n = genet_recv(pkt);
    {
        const u8 *pl; u32 seq, ack; u8 fl; int plen;
        if (n == 0 || !parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen) ||
            (fl & 0x12) != 0x12 || ack != isn + 1) {
            put_str("tcp: no SYN-ACK\n"); return 6;
        }
        server_isn = seq;
    }

    /* ACK + HTTP GET. */
    build_tcp_frame_genet(pkt, gw_mac, pi_ip, host_ip, 12345, 8080,
                          isn + 1, server_isn + 1, 0x18, http_get, 18);
    genet_send(pkt, 14 + 20 + 20 + 18);

    /* Receive the HTTP response: first the "HTTP/" headers segment (may be
     * preceded by a pure ACK), then the body segment (http.server splits them). */
    {
        const u8 *pl; u32 seq, ack; u8 fl; int plen, j;
        for (i = 0; i < 200000; i++) {
            n = genet_recv(pkt);
            if (n && parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen) &&
                (fl & 0x10) && plen >= 5 && pl[0] == 'H' && pl[1] == 'T' &&
                pl[2] == 'T' && pl[3] == 'P' && pl[4] == '/')
                break;
        }
        if (i == 200000) { put_str("tcp: no HTTP reply\n"); return 6; }
        put_str("[body] ");
        for (i = 0; i < 100000; i++) {
            n = genet_recv(pkt);
            if (n && parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen) && plen > 0) {
                for (j = 0; j < plen; j++) put_ch((char)pl[j]);
                put_str("\n");
                /* ACK the body so the peer stops retransmitting. */
                build_tcp_frame_genet(pkt, gw_mac, pi_ip, host_ip, 12345, 8080,
                                      isn + 1, seq + plen, 0x10, 0, 0);
                genet_send(pkt, 14 + 20 + 20);
                put_str("[ack]\n");
                return 0;
            }
        }
        put_str("\n");
        /* No separate body segment — the headers segment already carried it. */
        build_tcp_frame_genet(pkt, gw_mac, pi_ip, host_ip, 12345, 8080,
                              isn + 1, seq + plen, 0x10, 0, 0);
        genet_send(pkt, 14 + 20 + 20);
        put_str("[ack]\n");
        return 0;
    }
}

/* ---- DNS A query (ported from net_test.c, transport = GENET) ---- */

static void build_dns_query_genet(u8 *p)
{
    int i = 0;
    p[i++] = 0x12; p[i++] = 0x34;   /* ID */
    p[i++] = 0x01; p[i++] = 0x00;   /* flags: RD */
    p[i++] = 0x00; p[i++] = 0x01;   /* QDCOUNT = 1 */
    p[i++] = 0x00; p[i++] = 0x00;   /* ANCOUNT */
    p[i++] = 0x00; p[i++] = 0x00;   /* NSCOUNT */
    p[i++] = 0x00; p[i++] = 0x00;   /* ARCOUNT */
    p[i++] = 7;
    p[i++] = 'e'; p[i++] = 'x'; p[i++] = 'a'; p[i++] = 'm'; p[i++] = 'p'; p[i++] = 'l'; p[i++] = 'e';
    p[i++] = 3;
    p[i++] = 'c'; p[i++] = 'o'; p[i++] = 'm';
    p[i++] = 0;                      /* name terminator */
    p[i++] = 0x00; p[i++] = 0x01;    /* QTYPE = A */
    p[i++] = 0x00; p[i++] = 0x01;    /* QCLASS = IN */
}

static int parse_dns_reply_genet(const u8 *rxpkt, int len, u8 *ip)
{
    return schild_parse_dns_reply(rxpkt, len, ip);
}

int genet_dns_test(void)
{
    static const u8 pi_ip[4]  = { 192, 168, 4, 2 };
    static const u8 dns_ip[4] = { 192, 168, 4, 1 };
    u8 gw_mac[6];
    u8 pkt[2048];
    u8 ip[4];
    int i, n;

    {
        int r = genet_init(pi_mac);
        if (r < 0) return (r == -1) ? 4 : 5;
    }

    /* ARP the DNS server (192.168.4.1 = the gateway). */
    build_arp_genet(pkt, pi_mac, pi_ip, dns_ip);
    genet_send(pkt, 42);
    for (n = 0, i = 0; i < 100000 && n == 0; i++) n = genet_recv(pkt);
    if (n == 0 || pkt[21] != 0x02) { put_str("dns: no ARP reply\n"); return 2; }
    for (i = 0; i < 6; i++) gw_mac[i] = pkt[22 + i];

    /* Ethernet + IPv4 + UDP + DNS A query for example.com. */
    for (i = 0; i < 6; i++) pkt[i] = gw_mac[i];
    for (i = 0; i < 6; i++) pkt[6 + i] = pi_mac[i];
    pkt[12] = 0x08; pkt[13] = 0x00;
    build_dns_query_genet(pkt + 14 + 20 + 8);
    build_udp_genet(pkt + 14 + 20, 53000, 53, pi_ip, dns_ip, pkt + 14 + 20 + 8, 29);
    build_ipv4_genet(pkt + 14, 20 + 8 + 29, 17, pi_ip, dns_ip);

    genet_send(pkt, 14 + 20 + 8 + 29);

    for (n = 0, i = 0; i < 200000 && n == 0; i++) n = genet_recv(pkt);
    if (n == 0 || !parse_dns_reply_genet(pkt, n, ip)) { put_str("dns: no reply\n"); return 3; }

    put_str("dns: resolved = ");
    for (i = 0; i < 4; i++) { if (i) put_ch('.'); put_dec(ip[i]); }
    put_str("\n");
    return 0;
}

/* ---- TCP server (passive open, ported from net_test.c) ---- */

int genet_tcp_server_test(void)
{
    static const u8 pi_ip[4]   = { 192, 168, 4, 2 };
    static const u8 host_ip[4] = { 192, 168, 4, 1 };
    const u32 sisn = 0x87654321u;
    u32 client_isn = 0;
    u16 client_port = 0;
    u8 client_mac[6];
    u8 pkt[2048];
    int i, j, n;

    {
        int r = genet_init(pi_mac);
        if (r < 0) return (r == -1) ? 4 : 5;
    }

    /* Wait for the incoming SYN on port 8081, answering ARP who-has for our IP
     * (the host ARPs for 192.168.4.2 before it can send the SYN). */
    put_str("tcp-srv: waiting for SYN on 8081\n");
    for (i = 0; i < 100000; i++) {
        const u8 *pl; u32 seq, ack; u8 fl; int plen;
        n = genet_recv(pkt);
        if (n) {
            if (pkt[12] == 0x08 && pkt[13] == 0x06 &&
                pkt[20] == 0x00 && pkt[21] == 0x01 &&
                pkt[38] == 192 && pkt[39] == 168 && pkt[40] == 4 && pkt[41] == 2) {
                build_arp_reply_genet(pkt, pi_mac, pi_ip);
                genet_send(pkt, 42);
            }
            if (parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen) &&
                (fl & 0x02) && !(fl & 0x10) &&
                (((u16)pkt[36] << 8) | pkt[37]) == 8081) {
                client_isn = seq;
                client_port = ((u16)pkt[34] << 8) | pkt[35];
                for (j = 0; j < 6; j++) client_mac[j] = pkt[6 + j];
                break;
            }
        }
        udelay(100);
    }
    if (i == 100000) { put_str("tcp-srv: no SYN\n"); return 6; }

    /* SYN-ACK. */
    build_tcp_frame_genet(pkt, client_mac, pi_ip, host_ip, 8081, client_port,
                          sisn, client_isn + 1, 0x12, 0, 0);
    genet_send(pkt, 14 + 20 + 20);

    /* Wait for the client ACK (ack == sisn + 1). */
    for (i = 0; i < 100000; i++) {
        const u8 *pl; u32 seq, ack; u8 fl; int plen;
        n = genet_recv(pkt);
        if (n && parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen) &&
            (fl & 0x10) && !(fl & 0x02) && ack == sisn + 1 &&
            (((u16)pkt[36] << 8) | pkt[37]) == 8081) {
            put_str("tcp-srv: ACK received\n");
            return 0;
        }
        udelay(100);
    }
    put_str("tcp-srv: no ACK\n");
    return 6;
}

/* ---- Folder-exchange Phase 2: serve the stored tar over passive HTTP/1.0 ----
 * Listens on port 8080 (answering ARP who-has for our IP), handshakes, then
 * streams the stored body (skipping the client's HTTP response header) in
 * segments.  `received` is the total stored byte count (header + body). */
static int genet_serve_tar(int received)
{
    static const u8 pi_ip[4]   = { 192, 168, 4, 2 };
    static const u8 host_ip[4] = { 192, 168, 4, 1 };
    static const u8 hdr[] = "HTTP/1.0 200 OK\r\nContent-Type: application/x-tar\r\nConnection: close\r\n\r\n";
    const u32 sisn = 0x87654321u;
    u32 client_isn = 0;
    u16 client_port = 0;
    u8 client_mac[6];
    u8 pkt[2048];
    int i, j, n;
    int body_off = -1;
    int body_len;
    int sent = 0;
    int segs = 0;
    int chunk;

    /* Find the HTTP header/body boundary ("\r\n\r\n") in the stored download. */
    for (i = 0; i + 3 < received; i++) {
        if (TAR_BUF[i] == '\r' && TAR_BUF[i + 1] == '\n' &&
            TAR_BUF[i + 2] == '\r' && TAR_BUF[i + 3] == '\n') {
            body_off = i + 4;
            break;
        }
    }
    if (body_off < 0) { put_str("srv: no header end\n"); return 8; }
    body_len = received - body_off;
    put_str("net: serving "); put_dec(body_len); put_str(" bytes on 8080\n");

    /* 1. Wait for the host's SYN (answering ARP who-has for our IP). */
    for (i = 0; i < 300000; i++) {
        const u8 *pl; u32 seq, ack; u8 fl; int plen;
        n = genet_recv_wait(pkt);
        if (n) {
            if (pkt[12] == 0x08 && pkt[13] == 0x06 && pkt[20] == 0x00 && pkt[21] == 0x01 &&
                pkt[38] == pi_ip[0] && pkt[39] == pi_ip[1] && pkt[40] == pi_ip[2] && pkt[41] == pi_ip[3]) {
                build_arp_reply_genet(pkt, pi_mac, pi_ip);
                genet_send(pkt, 42);
            }
            if (parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen) &&
                (fl & 0x02) && !(fl & 0x10) &&
                (((u16)pkt[36] << 8) | pkt[37]) == 8080) {
                client_isn = seq;
                client_port = ((u16)pkt[34] << 8) | pkt[35];
                for (j = 0; j < 6; j++) client_mac[j] = pkt[6 + j];
                break;
            }
        }
    }
    if (i == 300000) { put_str("srv: no SYN\n"); return 9; }

    /* 2. SYN-ACK. */
    build_tcp_frame_genet(pkt, client_mac, pi_ip, host_ip, 8080, client_port,
                          sisn, client_isn + 1, 0x12, 0, 0);
    genet_send(pkt, 14 + 20 + 20);

    /* 3. Wait for the ACK + GET request (advance the client ack by the GET len). */
    {
        u32 client_ack = client_isn + 1;
        for (i = 0; i < 300000; i++) {
            const u8 *pl; u32 seq, ack; u8 fl; int plen;
            n = genet_recv_wait(pkt);
            if (n && parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen) &&
                (fl & 0x10) && ack == sisn + 1 && plen > 0) {
                client_ack = client_isn + 1 + plen;
                break;
            }
        }
        if (i == 300000) { put_str("srv: no GET\n"); return 10; }
        client_isn = client_ack;   /* reuse as the running ack field */
    }

    /* 4. Stream the response header + body, then FIN. */
    build_tcp_frame_genet(pkt, client_mac, pi_ip, host_ip, 8080, client_port,
                          sisn + 1, client_isn, 0x18, hdr, sizeof(hdr) - 1);
    genet_send(pkt, 14 + 20 + 20 + sizeof(hdr) - 1);
    {
        u32 sseq = sisn + 1 + (sizeof(hdr) - 1);
        for (sent = 0; sent < body_len; sent += chunk) {
            chunk = body_len - sent;
            if (chunk > 1400) chunk = 1400;
            build_tcp_frame_genet(pkt, client_mac, pi_ip, host_ip, 8080, client_port,
                                  sseq, client_isn, 0x18,
                                  (const u8 *)(TAR_BUF + body_off + sent), chunk);
            genet_send(pkt, 14 + 20 + 20 + chunk);
            sseq += chunk;
            segs++;
        }
        /* FIN (the HTTP/1.0 connection is close-delimited). */
        build_tcp_frame_genet(pkt, client_mac, pi_ip, host_ip, 8080, client_port,
                              sseq, client_isn, 0x11, 0, 0);
        genet_send(pkt, 14 + 20 + 20);
    }
    put_str("net: served "); put_dec(body_len); put_str(" bytes in ");
    put_dec(segs); put_str(" segs\n");

    /* Phase 3: SHA-256 of the served body (integrity, GENET-HLR-13). */
    {
        unsigned long long hash[4];
        schild_sha256((const void *)(TAR_BUF + body_off), body_len, hash);
        put_str("net: sha256 ");
        put_hex64(hash[0]); put_hex64(hash[1]); put_hex64(hash[2]); put_hex64(hash[3]);
        put_str("\n");
    }
    return 0;
}

/* ---- Consolidated network stack: one init, then the full sequence ---- */

int genet_net_run_attached(void);

int genet_net_run(void)
{
    int r = genet_init(pi_mac);
    if (r < 0) return (r == -1) ? 4 : 5;
    if (!genet_irq_setup()) return 7;   /* GENET IRQ path setup failed */
    genet_irq_mode = 1;
    /* Enable the RX interrupt only after the seL4 handler is bound, so a
     * stale U-Boot RX buffer cannot fire an undelivered IRQ. */
    genet_irq_enable_rx();
    return genet_net_run_attached();
}

/* The protocol sequence (ARP -> DHCP -> TCP/HTTP -> DNS), after the init. */
int genet_net_run_attached(void)
{
    static const u8 pi_ip[4]   = { 192, 168, 4, 2 };   /* our static IP (pre-DHCP) */
    static const u8 host_ip[4] = { 192, 168, 4, 1 };   /* gateway + DHCP/DNS/HTTP host */
    static const u8 http_get[] = "GET /backup.tar HTTP/1.0\r\n\r\n";
    const u32 isn = 0x12345678u;
    u8 gw_mac[6], offered_ip[4], resolved_ip[4];
    u8 pkt[2048];
    int i, n;

    /* --- ARP: resolve the gateway MAC --- */
    build_arp_genet(pkt, pi_mac, pi_ip, host_ip);
    genet_send(pkt, 42);
    for (n = 0, i = 0; i < 100000 && n == 0; i++) n = genet_recv_wait(pkt);
    if (n == 0 || pkt[21] != 0x02) { put_str("net: no ARP reply\n"); return 2; }
    for (i = 0; i < 6; i++) gw_mac[i] = pkt[22 + i];
    put_str("net: ARP ok\n");

    /* --- DHCP DISCOVER -> offered IP --- */
    for (i = 0; i < 6; i++) pkt[i] = 0xff;
    for (i = 0; i < 6; i++) pkt[6 + i] = pi_mac[i];
    pkt[12] = 0x08; pkt[13] = 0x00;
    build_dhcp_discover_genet(pkt + 14 + 20 + 8, pi_mac);
    build_udp_genet(pkt + 14 + 20, 68, 67, pi_ip, (const u8[]){255,255,255,255}, pkt + 14 + 20 + 8, 300);
    build_ipv4_genet(pkt + 14, 20 + 8 + 300, 17, pi_ip, (const u8[]){255,255,255,255});
    genet_send(pkt, 14 + 20 + 8 + 300);
    /* dnsmasq ARP-probes the offered IP for ~3 s before it sends the OFFER, so
     * keep waiting past those probe frames for a valid DHCP OFFER. */
    for (i = 0; i < 8; i++) {
        n = genet_recv_wait(pkt);
        if (n && parse_dhcp_offer_genet(pkt, n, offered_ip)) break;
    }
    if (i == 8) { put_str("net: no DHCP offer\n"); return 3; }
    put_str("net: DHCP offered IP = ");
    for (i = 0; i < 4; i++) { if (i) put_ch('.'); put_dec(offered_ip[i]); }
    put_str("\n");

    /* --- TCP client: SYN -> SYN-ACK -> ACK + HTTP GET --- */
    {
        u32 server_isn = 0;
        build_tcp_frame_genet(pkt, gw_mac, pi_ip, host_ip, 12345, 8080, isn, 0, 0x02, 0, 0);
        genet_send(pkt, 14 + 20 + 20);
        {
            const u8 *pl; u32 seq, ack; u8 fl; int plen;
            /* The host may ARP for our IP before it sends the SYN-ACK, so
             * skip non-TCP frames and keep waiting for the SYN-ACK. */
            for (i = 0; i < 8; i++) {
                n = genet_recv_wait(pkt);
                if (n && parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen) &&
                    (fl & 0x12) == 0x12 && ack == isn + 1) break;
            }
            if (i == 8) { put_str("net: no SYN-ACK\n"); return 6; }
            server_isn = seq;
        }
        build_tcp_frame_genet(pkt, gw_mac, pi_ip, host_ip, 12345, 8080,
                              isn + 1, server_isn + 1, 0x18, http_get, sizeof(http_get) - 1);
        genet_send(pkt, 14 + 20 + 20 + sizeof(http_get) - 1);
        {
            const u8 *pl; u32 seq, ack; u8 fl; int plen, j;
            int received = 0;
            int segs = 0;
            for (i = 0; i < 200000; i++) {
                n = genet_recv_wait(pkt);
                if (n && parse_tcp_genet(pkt, n, &seq, &ack, &fl, &pl, &plen)) {
                    if (plen > 0) {
                        for (j = 0; j < plen && received + j < TAR_BUF_SIZE; j++)
                            TAR_BUF[received + j] = pl[j];
                        received += plen;
                        segs++;
                        build_tcp_frame_genet(pkt, gw_mac, pi_ip, host_ip, 12345, 8080,
                                              isn + sizeof(http_get), seq + plen, 0x10, 0, 0);
                        genet_send(pkt, 14 + 20 + 20);
                    }
                    if (fl & 0x01) break;   /*  the FIN closes the HTTP/1.0 conn */
                }
            }
            put_str("net: downloaded "); put_dec(received); put_str(" bytes in ");
            put_dec(segs); put_str(" segs\n");
            /* Phase 2 sanity: the buffer is mapped + written.  First byte is the
             * HTTP response header ('H'), the last is the final tar byte. */
            put_str("net: tar buf [");
            put_dec((int)TAR_BUF[0]); put_ch(' ');
            put_dec((int)TAR_BUF[received - 1]); put_str("]\n");
            /* Phase 2: serve the stored tar back over passive HTTP/1.0 (port 8080). */
            genet_serve_tar(received);
        }
    }

    /* --- DNS: resolve example.com --- */
    for (i = 0; i < 6; i++) pkt[i] = gw_mac[i];
    for (i = 0; i < 6; i++) pkt[6 + i] = pi_mac[i];
    pkt[12] = 0x08; pkt[13] = 0x00;
    build_dns_query_genet(pkt + 14 + 20 + 8);
    build_udp_genet(pkt + 14 + 20, 53000, 53, pi_ip, host_ip, pkt + 14 + 20 + 8, 29);
    build_ipv4_genet(pkt + 14, 20 + 8 + 29, 17, pi_ip, host_ip);
    genet_send(pkt, 14 + 20 + 8 + 29);
    for (i = 0; i < 200000; i++) {
        n = genet_recv_wait(pkt);
        if (n && parse_dns_reply_genet(pkt, n, resolved_ip)) break;   /* skip FIN/etc */
    }
    if (i == 200000) { put_str("net: no DNS reply\n"); return 7; }
    put_str("net: DNS resolved = ");
    for (i = 0; i < 4; i++) { if (i) put_ch('.'); put_dec(resolved_ip[i]); }
    put_str("\n");

    return 0;
}

/* ---- ELF-child entry (own VSpace) ---- */

static inline void genet_signal(u64 dest)
{
    register u64 x0 asm("x0") = dest;
    register u64 x1 asm("x1") = 0;
    register u64 x7 asm("x7") = -3;   /* seL4_SysSend */
    __asm__ volatile("svc #0" : "+r"(x0), "+r"(x1) : "r"(x7) : "memory");
}

/* Child-side entry: the root mapped the GENET MMIO (0xfd580000 -> 0x500000),
 * the 2 MiB DMA frame (-> 0x800000), wrote the DMA physical base into the first
 * word of the TX scratch, and granted the DMA-frame cap to the child CNode
 * slot 5.  Re-attach, run the MAC setup + the stack, signal the result. */
void genet_child_main(void)
{
    mac = (volatile u8 *)0x500000;
    rx_bufs = (u8 *)0x600000;
    /* GENET-LLR-8.1: drop any stale line before reading the handoff word the
     * root cleaned to DRAM (the child maps the same frame at 0x600000). */
    page_invalidate((u64)(rx_bufs + RX_TOTAL_BUFSIZE),
                    (u64)(rx_bufs + RX_TOTAL_BUFSIZE) + 8);
    rx_bufs_pa = *(volatile u64 *)(rx_bufs + RX_TOTAL_BUFSIZE);
    tx_buf_pa = rx_bufs_pa + RX_TOTAL_BUFSIZE;
    tx_buf = rx_bufs + RX_TOTAL_BUFSIZE;
    tx_index = 0;
    rx_index = 0;
    schild_set_ipc_buf(0x900000);   /* the child IPC buffer (root-mapped) */
    schild_set_dma_cap(5);

    if (genet_mac_setup(pi_mac) < 0) {
        genet_signal(4);
    } else {
        if (schild_genet_irq_setup()) {
            genet_irq_mode = 1;
            genet_irq_enable_rx();   /* after the child's IRQ handler is bound */
        }
        genet_net_run_attached();
    }

    genet_signal(4);
    for (;;) { }
}

/* Child dispatcher: the root writes the mode flag into the IPC buffer's first
 * word before the TCB launch (1 = GENET/Pi 4, 0 = virtio-net/QEMU). */
void schild_net_elf_child_main(void);

void child_dispatch(void)
{
    /* GENET = Pi 4 = SMP kernel (syscall-label shift +1); virtio-net = QEMU =
     * non-SMP (shift 0).  The same root task serves both, so the child must
     * pick the shift from its dispatch mode. */
    schild_set_label_shift(*(volatile u64 *)0x900000 == 1 ? 1 : 0);
    if (*(volatile u64 *)0x900000 == 1)
        genet_child_main();
    else
        schild_net_elf_child_main();
}
