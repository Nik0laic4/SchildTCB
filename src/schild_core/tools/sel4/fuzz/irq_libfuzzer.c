/* C4 irq libFuzzer harness — coverage-guided fuzz of the seL4 IRQ/notification
 * syscall wrappers in schild_sel4_ipc.c: IOAPIC/MSI issue, IRQHandler bind/ack,
 * SchedContext configure/bind/unbind.
 *
 * No-drift: #include the real schild_sel4_ipc.c.  The seL4 `syscall`
 * instruction in raw_send is neutralized by -DSCHILD_FUZZ_NO_SYSCALL (inert in
 * the real build); the MR buffer reads are kept, so the memory-safety path is
 * still exercised.
 *
 * Build: clang -fsanitize=fuzzer,address,undefined -O1 -g -I../src \
 *        -DSCHILD_FUZZ_NO_SYSCALL -o irq_libfuzzer irq_libfuzzer.c
 */
#include <stdint.h>
#include <stddef.h>

typedef unsigned long long u64;
typedef          long long i64;

/* Proved Ada packer (Schild_IPC_MR) is not in the C fuzz build; provide the
 * raw-store oracle stubs (same shape as seam_fuzz.c). */
void schild_set_mr(void *w, int n, u64 v) { ((volatile u64 *)w)[n] = v; }
void schild_set_extra(void *w, int n, u64 v) { ((volatile u64 *)w)[n] = v; }

/* Extern globals referenced by the compiled-in schild_sel4_ipc.c. */
volatile u64 schild_call_mr[4] = {0, 0, 0, 0};
volatile u64 schild_recv_mr[4] = {0, 0, 0, 0};

static unsigned char g_ipc_buf[4096] __attribute__((aligned(8)));

#include "../src/schild_sel4_ipc.c"

static u64 load64(const uint8_t *d, size_t n, size_t i) {
    u64 v = 0;
    size_t base = i * 8;
    for (size_t j = 0; j < 8; j++)
        v = (v << 8) | (base + j < n ? d[base + j] : (uint8_t)(i + j));
    return v;
}

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    if (schild_ipc_buf_addr == 0) schild_ipc_buf_addr = (u64)g_ipc_buf;

    u64 a0 = load64(data, size, 0), a1 = load64(data, size, 1);
    u64 a2 = load64(data, size, 2), a3 = load64(data, size, 3);
    u64 a4 = load64(data, size, 4), a5 = load64(data, size, 5);
    u64 a6 = load64(data, size, 6), a7 = load64(data, size, 7);
    u64 a8 = load64(data, size, 8);

    (void)schild_sel4_irq_control_get_ioapic(a0, a1, a2, a3, a4, a5, a6, a7, a8);
    (void)schild_sel4_irq_control_get_msi   (a0, a1, a2, a3, a4, a5, a6, a7, a8);
    (void)schild_sel4_irq_handler_set_notification(a0, a1);
    (void)schild_sel4_irq_handler_ack(a0);
    (void)schild_sel4_schedcontrol_configureflags(a0, a1, a2, a3, a4, a5, a6);
    (void)schild_sel4_schedcontext_bind(a0, a1);
    (void)schild_sel4_schedcontext_unbind(a0);
    return 0;
}
