/* Copyright (C) 2026 Aleksandr Irganov
 * SPDX-License-Identifier: GPL-2.0-only
 *
 * Schild TCB -- Broadcom GENETv5 Ethernet register map (Raspberry Pi 4).
 *
 * Derived from U-Boot drivers/net/bcmgenet.c (GENETv5, RPi4) and the Linux
 * bcmgenet driver.  The GENET sits at physical 0x7d580000 (the "ethernet@7d580000"
 * node in bcm2711.dtsi); DMA descriptor rings live in MMIO at GENET_RX_OFF /
 * GENET_TX_OFF, RX buffers are normal DMA-coherent RAM.
 */
#ifndef GENET_H
#define GENET_H

typedef unsigned long long u64;
typedef unsigned int       u32;
typedef unsigned short     u16;
typedef unsigned char      u8;

/* ------------------------------------------------------------------ */
/* Register blocks                                                     */
/* ------------------------------------------------------------------ */
#define GENET_SYS_OFF    0x0000
#define GENET_EXT_OFF    0x0080
#define GENET_RBUF_OFF   0x0300
#define GENET_UMAC_OFF   0x0800
#define GENET_RX_OFF     0x2000
#define GENET_TX_OFF     0x4000

/* System block */
#define SYS_REV_CTRL        (GENET_SYS_OFF + 0x00)
#define SYS_PORT_CTRL       (GENET_SYS_OFF + 0x04)
#define PORT_MODE_EXT_GPHY  3
#define SYS_RBUF_FLUSH_CTRL (GENET_SYS_OFF + 0x08)
#define SYS_TBUF_FLUSH_CTRL (GENET_SYS_OFF + 0x0c)

/* External block */
#define EXT_RGMII_OOB_CTRL  (GENET_EXT_OFF + 0x0c)
#define RGMII_LINK          (1u << 4)
#define OOB_DISABLE         (1u << 5)
#define RGMII_MODE_EN       (1u << 6)
#define ID_MODE_DIS         (1u << 16)

/* External GPHY (BCM54210E) control — Linux bcmgenet_phy_power_set(). */
#define EXT_GPHY_CTRL       (GENET_EXT_OFF + 0x1c)   /* 0x9c */
#define EXT_CFG_IDDQ_BIAS   (1u << 0)
#define EXT_CFG_PWR_DOWN    (1u << 1)
#define EXT_CFG_IDDQ_GLOBAL_PWR (1u << 3)
#define EXT_CK25_DIS        (1u << 4)
#define EXT_GPHY_RESET      (1u << 5)

/* RX buffer block */
#define RBUF_CTRL           (GENET_RBUF_OFF + 0x00)
#define RBUF_64B_EN         (1u << 0)
#define RBUF_ALIGN_2B       (1u << 1)
#define RBUF_CHK_CTRL       (GENET_RBUF_OFF + 0x14)
#define RBUF_RXCHK_EN       (1u << 0)
#define RBUF_L3_PARSE_DIS   (1u << 5)
#define RBUF_TBUF_SIZE_CTRL (GENET_RBUF_OFF + 0xb4)

/* TX buffer block (GENETv2+ tbuf_offset = 0x600, but it lives inside the
 * RBUF block, so the absolute offset is GENET_RBUF_OFF + 0x600 = 0x900 —
 * exactly like Linux bcmgenet_rbuf_writel(base, tbuf_offset + TBUF_CTRL)). */
#define TBUF_CTRL           (GENET_RBUF_OFF + 0x600)
#define TBUF_64B_EN         (1u << 0)

/* UMAC block */
#define UMAC_CMD            (GENET_UMAC_OFF + 0x008)
#define UMAC_MAC0           (GENET_UMAC_OFF + 0x00c)
#define UMAC_MAC1           (GENET_UMAC_OFF + 0x010)
#define UMAC_MAX_FRAME_LEN  (GENET_UMAC_OFF + 0x014)
#define UMAC_TX_FLUSH       (GENET_UMAC_OFF + 0x334)
#define UMAC_MIB_CTRL       (GENET_UMAC_OFF + 0x580)
#define MDIO_CMD            (GENET_UMAC_OFF + 0x614)
#define UMAC_MDF_CTRL       (GENET_UMAC_OFF + 0x650)
#define UMAC_MDF_ADDR       (GENET_UMAC_OFF + 0x654)

/* GENETv5 HFB (Hardware Filter Block) control registers (hfb_reg_offset). */
#define HFB_CTRL            0xfc00
#define HFB_FLT_ENABLE_V3PLUS 0xfc04

/* UMAC_CMD bits */
#define CMD_TX_EN        (1u << 0)
#define CMD_RX_EN        (1u << 1)
#define CMD_SPEED_SHIFT  2
#define CMD_SPEED_MASK   3
#define UMAC_SPEED_10    0
#define UMAC_SPEED_100   1
#define UMAC_SPEED_1000  2
#define UMAC_SPEED_2500  3
#define CMD_SW_RESET     (1u << 13)
#define CMD_LCL_LOOP_EN  (1u << 15)
#define CMD_RMT_LOOP_EN  (1u << 25)
#define CMD_PROMISC      (1u << 4)

/* MIB reset bits */
#define MIB_RESET_RX    (1u << 0)
#define MIB_RESET_RUNT  (1u << 1)
#define MIB_RESET_TX    (1u << 2)

/* MIB counter block (UMAC_MIB_START = 0x400 within UMAC, absolute 0xc00).
 * Counters are directly readable 32-bit registers (no index latch), laid out
 * as in Linux bcmgenet.h: RX block 0x400..0x473, 0xc gap, TX block 0x480.. */
#define UMAC_MIB_START      (GENET_UMAC_OFF + 0x400)   /* 0xc00 */
#define MIB_TX_PKTS         (UMAC_MIB_START + 0xa8)    /* 0xca8: transmitted packets */
#define MIB_TX_MCA          (UMAC_MIB_START + 0xac)    /* 0xcac: multicast frames */
#define MIB_TX_BCAST        (UMAC_MIB_START + 0xb0)    /* 0xcb0: broadcast frames */
#define MIB_TX_BYTES        (UMAC_MIB_START + 0xe8)    /* 0xce8: transmitted bytes */
#define MIB_TX_GOOD_PKTS    (UMAC_MIB_START + 0xec)    /* 0xcec: good packets */
#define MIB_TX_UC           (UMAC_MIB_START + 0xf0)    /* 0xcf0: unicast frames */

/* RX MIB counters (bcmgenet_rx_counters, base UMAC_MIB_START=0xc00). */
#define MIB_RX_PKTS         (UMAC_MIB_START + 0x28)    /* 0xc28: received packets */
#define MIB_RX_BCAST        (UMAC_MIB_START + 0x34)    /* 0xc34: received broadcast */
#define MIB_RX_GOOD_PKTS    (UMAC_MIB_START + 0x64)    /* 0xc64: received good packets */
#define MIB_RX_UC           (UMAC_MIB_START + 0x68)    /* 0xc68: received unicast */
#define MIB_RX_FCS          (UMAC_MIB_START + 0x38)    /* 0xc38: FCS error */
#define MIB_RX_ALN          (UMAC_MIB_START + 0x48)    /* 0xc48: alignment error */
#define MIB_RX_FLR          (UMAC_MIB_START + 0x4c)    /* 0xc4c: frame length out of range */
#define MIB_RX_OVR          (UMAC_MIB_START + 0x58)    /* 0xc58: oversize */
#define MIB_RX_JBR          (UMAC_MIB_START + 0x5c)    /* 0xc5c: jabber */
#define MIB_RX_RUNT_CNT     (UMAC_MIB_START + 0xf4)    /* 0xcf4: runt count */
#define MIB_RX_RUNT_FCS     (UMAC_MIB_START + 0xf8)    /* 0xcf8: runt with FCS err */
#define MIB_RX_RUNT_FCS_ALN (UMAC_MIB_START + 0xfc)    /* 0xcfc: runt FCS+align */

/* RBUF energy control (EEE/PM bits can kill RX while link stays up). */
#define RBUF_ENERGY_CTRL    (GENET_RBUF_OFF + 0x9c)    /* 0x39c */
#define RBUF_EEE_EN         (1u << 0)
#define RBUF_PM_EN          (1u << 1)

/* ------------------------------------------------------------------ */
/* Clock Manager (CPRMAN) — GENET250 reference clock (BCM2711/Pi 4).  */
/* CM block base 0xfe101000 (ARM high-peripheral view).               */
/* ------------------------------------------------------------------ */
#define CM_BLOCK_BASE       0xfe100000u  /* 64 KiB-aligned page containing CM_GENET250CTL */
#define CM_GENET250CTL_OFF  0x11e8       /* CM_GENET250CTL offset within CM_BLOCK_BASE */
#define CM_PASSWD           0x5a000000u
#define CM_ENABLE           (1u << 4)
#define CM_KILL             (1u << 5)

/* GENET internal CLKGEN (per-function clock enables).  Lives on its own
 * 4 KiB page at GENET base + 0x60000; CLKGEN itself is at +0x48 within that
 * page (absolute 0xfd5e0048). */
#define GENET_CLKGEN_PAGE   0x60000
#define GENET_CLKGEN_OFF    0x48

/* EXT block power management — the DLL (bit 1) generates the RGMII TX clock.
 * Linux bcmgenet_power_up() clears EXT_PWR_DOWN_DLL|BIAS|ENERGY_DET_MASK; if
 * the DLL is powered down the UniMAC still counts the frame (MIB TX++) and the
 * DMA "eats" the descriptor, but the RGMII TXC is dead -> total TX silence. */
#define EXT_EXT_PWR_MGMT     (GENET_EXT_OFF + 0x00)   /* 0x80 */
#define EXT_PWR_DOWN_BIAS    (1u << 0)
#define EXT_PWR_DOWN_DLL     (1u << 1)
#define EXT_IDDQ_GLBL_PWR    (1u << 7)
#define EXT_PHY_RESET        (1u << 8)
#define EXT_ENERGY_DET_MASK  (1u << 12)
#define EXT_PWR_DOWN_PHY_TX  (1u << 16)
#define EXT_PWR_DOWN_PHY_RX  (1u << 17)
#define EXT_PWR_DOWN_PHY_SD  (1u << 18)
#define EXT_PWR_DOWN_PHY_RD  (1u << 19)
#define EXT_PWR_DOWN_PHY_EN  (1u << 20)

/* MDIO_CMD bits */
#define MDIO_START_BUSY  (1u << 29)
#define MDIO_READ_FAIL   (1u << 28)
#define MDIO_RD          (2u << 26)
#define MDIO_WR          (1u << 26)
#define MDIO_PMD_SHIFT   21
#define MDIO_PMD_MASK    0x1f
#define MDIO_REG_SHIFT   16
#define MDIO_REG_MASK    0x1f

/* ------------------------------------------------------------------ */
/* DMA descriptors                                                     */
/* ------------------------------------------------------------------ */
#define TOTAL_DESCS         256
#define RX_DESCS            TOTAL_DESCS
#define TX_DESCS            TOTAL_DESCS
#define DEFAULT_Q           0x10

#define DMA_EN               (1u << 0)
#define DMA_RING_BUF_EN_SHIFT 1
#define DMA_BUFLENGTH_MASK   0x0fff
#define DMA_BUFLENGTH_SHIFT  16
#define DMA_RING_SIZE_SHIFT  16
#define DMA_OWN              0x8000
#define DMA_EOP              0x4000
#define DMA_SOP              0x2000
#define DMA_WRAP             0x1000
#define DMA_MAX_BURST_LENGTH 0x8
#define DMA_TX_APPEND_CRC    0x0040
#define DMA_TX_QTAG_SHIFT    7

#define DMA_RING_SIZE        0x40
#define DMA_RINGS_SIZE       (DMA_RING_SIZE * (DEFAULT_Q + 1))

#define DMA_DESC_LENGTH_STATUS 0x00
#define DMA_DESC_ADDRESS_LO    0x04
#define DMA_DESC_ADDRESS_HI    0x08
#define DMA_DESC_SIZE          12

#define GENET_RDMA_REG_OFF  (GENET_RX_OFF + TOTAL_DESCS * DMA_DESC_SIZE)
#define GENET_TDMA_REG_OFF  (GENET_TX_OFF + TOTAL_DESCS * DMA_DESC_SIZE)

#define DMA_FC_THRESH_HI    (RX_DESCS >> 4)
#define DMA_FC_THRESH_LO    5
#define DMA_FC_THRESH_VALUE ((DMA_FC_THRESH_LO << 16) | DMA_FC_THRESH_HI)

#define TDMA_RING_REG_BASE  (GENET_TDMA_REG_OFF + DEFAULT_Q * DMA_RING_SIZE)
#define TDMA_READ_PTR       (TDMA_RING_REG_BASE + 0x00)
#define TDMA_CONS_INDEX     (TDMA_RING_REG_BASE + 0x08)
#define TDMA_PROD_INDEX     (TDMA_RING_REG_BASE + 0x0c)
#define DMA_RING_BUF_SIZE   0x10
#define DMA_START_ADDR      0x14
#define DMA_END_ADDR        0x1c
#define DMA_MBUF_DONE_THRESH 0x24
#define TDMA_FLOW_PERIOD    (TDMA_RING_REG_BASE + 0x28)
#define TDMA_WRITE_PTR      (TDMA_RING_REG_BASE + 0x2c)

#define RDMA_RING_REG_BASE  (GENET_RDMA_REG_OFF + DEFAULT_Q * DMA_RING_SIZE)
#define RDMA_WRITE_PTR      (RDMA_RING_REG_BASE + 0x00)
#define RDMA_PROD_INDEX     (RDMA_RING_REG_BASE + 0x08)
#define RDMA_CONS_INDEX     (RDMA_RING_REG_BASE + 0x0c)
#define RDMA_XON_XOFF_THRESH (RDMA_RING_REG_BASE + 0x28)
#define RDMA_READ_PTR       (RDMA_RING_REG_BASE + 0x2c)

/* ------------------------------------------------------------------ */
/* INTRL2_0 interrupt block (GENET_INTRL2_0_OFF = 0x0200, Linux bcmgenet.h).
 * The mask bits are active-low for the per-ring "done" IRQs: writing a bit to
 * INTRL2_CPU_MASK_CLEAR clears the mask (enables the IRQ), MASK_SET masks it. */
/* ------------------------------------------------------------------ */
#define GENET_INTRL2_0_OFF      0x0200
#define INTRL2_CPU_STAT         (GENET_INTRL2_0_OFF + 0x00)   /* 0x200 */
#define INTRL2_CPU_SET          (GENET_INTRL2_0_OFF + 0x04)   /* 0x204 */
#define INTRL2_CPU_CLEAR        (GENET_INTRL2_0_OFF + 0x08)   /* 0x208 */
#define INTRL2_CPU_MASK_STATUS  (GENET_INTRL2_0_OFF + 0x0c)   /* 0x20c */
#define INTRL2_CPU_MASK_SET     (GENET_INTRL2_0_OFF + 0x10)   /* 0x210 */
#define INTRL2_CPU_MASK_CLEAR   (GENET_INTRL2_0_OFF + 0x14)   /* 0x214 */

/* INTRL2 instance 0 interrupt bits (Linux bcmgenet.h). */
#define UMAC_IRQ_RXDMA_MBDONE   (1u << 13)
#define UMAC_IRQ_RXDMA_PDONE    (1u << 14)
#define UMAC_IRQ_RXDMA_BDONE    (1u << 15)
#define UMAC_IRQ_RXDMA_DONE     UMAC_IRQ_RXDMA_MBDONE
#define UMAC_IRQ_TXDMA_MBDONE   (1u << 16)
#define UMAC_IRQ_TXDMA_PDONE    (1u << 17)
#define UMAC_IRQ_TXDMA_BDONE    (1u << 18)
#define UMAC_IRQ_TXDMA_DONE     UMAC_IRQ_TXDMA_MBDONE

/* GENET GIC interrupt: bcm2711.dtsi wires the GENET to GIC_SPI 157 (IRQ0)
 * and 158 (IRQ1).  seL4 numbers IRQs as 32 (PPIs) + SPI. */
#define GENET_GIC_SPI           157
#define GENET_IRQ               (32 + GENET_GIC_SPI)   /* seL4 IRQ 189 */

#define TDMA_REG_BASE       (GENET_TDMA_REG_OFF + DMA_RINGS_SIZE)
#define RDMA_REG_BASE       (GENET_RDMA_REG_OFF + DMA_RINGS_SIZE)
#define DMA_RING_CFG        0x00
#define DMA_CTRL            0x04
#define DMA_STATUS          0x08
#define DMA_SCB_BURST_SIZE  0x0c

#define RX_BUF_LENGTH       2048
#define RX_TOTAL_BUFSIZE    (RX_BUF_LENGTH * RX_DESCS)
/* 64-byte status_64 block + 2-byte alignment pad (GENETv3+ layout). */
#define RX_BUF_OFFSET       66

/* MTU + padding (body + eth + vlan + brcmtag + fcs + pad), multiple of 256 */
#define ENET_MAX_MTU_SIZE   1536

#endif /* GENET_H */
