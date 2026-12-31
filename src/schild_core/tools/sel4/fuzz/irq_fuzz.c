/* C4 irq fuzz harness — host test of the seL4 IRQ/notification syscall wrappers.
 *
 * No-drift: #include the real schild_sel4_ipc.c.  The seL4 `syscall`
 * instruction in raw_send is neutralized by -DSCHILD_FUZZ_NO_SYSCALL (inert in
 * the real build); the MR buffer reads are kept, so the memory-safety path is
 * still exercised.  Boundary + random 64-bit inputs under ASan/UBSan.
 *
 * Build: gcc -fsanitize=address,undefined -O1 -g -I../src \
 *        -DSCHILD_FUZZ_NO_SYSCALL -o irq_fuzz irq_fuzz.c
 * Run:   ./irq_fuzz [iterations]
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>

typedef unsigned long long u64;
typedef          long long i64;

void schild_set_mr(void *w, int n, u64 v) { ((volatile u64 *)w)[n] = v; }
void schild_set_extra(void *w, int n, u64 v) { ((volatile u64 *)w)[n] = v; }

volatile u64 schild_call_mr[4] = {0, 0, 0, 0};
volatile u64 schild_recv_mr[4] = {0, 0, 0, 0};

static unsigned char g_ipc_buf[4096] __attribute__((aligned(8)));

#include "../src/schild_sel4_ipc.c"

/* xorshift64* deterministic PRNG. */
static u64 s = 0x9E3779B97F4A7C15ULL;
static u64 rnd(void) { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s; }

int main(int argc, char **argv) {
    unsigned long iters = 10000000UL;
    if (argc > 1) iters = strtoull(argv[1], 0, 10);
    schild_ipc_buf_addr = (u64)g_ipc_buf;

    const u64 edges[] = {0, 1, 0x7FFFFFFFFFFFFFFFULL, 0x8000000000000000ULL,
                         0xFFFFFFFFFFFFFFFFULL, 0xFFFFFFFFFFFFFFFEULL};

    for (unsigned long i = 0; i < iters; i++) {
        u64 a0 = (i < 6) ? edges[i] : rnd();
        u64 a1 = rnd(), a2 = rnd(), a3 = rnd(), a4 = rnd();
        u64 a5 = rnd(), a6 = rnd(), a7 = rnd(), a8 = rnd();

        (void)schild_sel4_irq_control_get_ioapic(a0, a1, a2, a3, a4, a5, a6, a7, a8);
        (void)schild_sel4_irq_control_get_msi   (a0, a1, a2, a3, a4, a5, a6, a7, a8);
        (void)schild_sel4_irq_handler_set_notification(a0, a1);
        (void)schild_sel4_irq_handler_ack(a0);
        (void)schild_sel4_schedcontrol_configureflags(a0, a1, a2, a3, a4, a5, a6);
        (void)schild_sel4_schedcontext_bind(a0, a1);
        (void)schild_sel4_schedcontext_unbind(a0);
    }

    printf("fuzzed %lu iterations, no ASan/UBSan violation\n", iters);
    return 0;
}
