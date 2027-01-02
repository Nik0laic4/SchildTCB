#!/bin/bash
# =============================================================================
# Build Root Task ELF for seL4 (user-space at 0x400000)
# Called from build.sh when SEL4_PRIMARY=1
# =============================================================================
set -e
cd "$(dirname "$0")"

# Reproducible-build hardening: map the absolute build root to a relative
# prefix in debug/macro info so no host path is embedded in compiler output.
# (BUILD_ROOT must be the repository root so the private/ overlay — which lives
# at <repo>/private, not under src/ — is resolved correctly.)
BUILD_ROOT="$(cd ../../../.. && pwd)"
# Reproducible-build hardening: map the build root to a relative prefix so no
# host path is embedded in compiler output. -fdebug-prefix-map is valid for
# Ada and C; -fmacro-prefix-map is C/C++ only (gnat1 rejects it for Ada).
PREFIX_MAP_ADA=(-fdebug-prefix-map="${BUILD_ROOT}=.")
PREFIX_MAP_C=(-fdebug-prefix-map="${BUILD_ROOT}=." -fmacro-prefix-map="${BUILD_ROOT}=.")

# Hardened profile (test-only, "leg 3" witness): HARDENED_ASSERT=1 adds
# -gnata (Assertion_Policy => Check) so the runtime mirror of pragma Assert /
# Pre / Post is enforced during the boot smoke test.  Off by default.
HARDENED_ASSERT="${HARDENED_ASSERT:-0}"
HARDENED_FLAGS=()
if [ "$HARDENED_ASSERT" = "1" ]; then
  HARDENED_FLAGS=(-gnata)
fi

# IOMMU (VT-d): -DSCHILD_IOMMU shifts the X86 arch invocation labels in the C
# shim (CONFIG_IOMMU inserts 3 extra labels).  Set SCHILD_IOMMU=1 when the
# kernel was built with KERNEL_IOMMU=ON.
if [ "${SCHILD_IOMMU:-0}" = "1" ] || [ "${SCHILD_IOMMU:-0}" = "ON" ]; then
  PREFIX_MAP_C+=(-DSCHILD_IOMMU=1)
fi

# M20: self-test fault injection (op=98 crash-containment / op=99 timeout) is
# compiled OUT of production. SCHILD_SELFTEST=1 re-enables it for the QEMU
# containment/timeout self-tests (run_tests.sh).
SELFTEST_CFLAG=""
if [ "${SCHILD_SELFTEST:-0}" = "1" ]; then
  SELFTEST_CFLAG="-DSCHILD_SELFTEST"
fi

# Reproducible-build hardening: pin the build timestamp so __DATE__/__TIME__ and
# compiler metadata are deterministic. Defaults to the last commit timestamp.
SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct 2>/dev/null || echo 0)}"
export SOURCE_DATE_EPOCH

TOOL="${TOOL:-$HOME/.local/share/alire/toolchains/gnat_native_14.2.1_06bb3def/bin}"
OBJ=obj/root_task
rm -rf "$OBJ" && mkdir -p "$OBJ"

# =============================================================================
# Two-circuit build profile: public (TCB scaffold, stub commercial modules)
# vs private (overlay real modules from private/).
# =============================================================================
PROFILE="${SCHILD_PROFILE:-public}"
OVERLAY="$OBJ/overlay"
# Stage 9.2: C runtime source for the audit bridge (schild_debug_render).
# Default is the public scaffold; the private profile overlays the real
# Schild_Debug_Render body from private/root_task/.
C_RUNTIME="src/schild_net_runtime.c"
if [ "$PROFILE" = "private" ]; then
    SAFE="$BUILD_ROOT/private/root_task"
    if [ ! -d "$SAFE" ]; then
        echo "  [RT] ERROR: private profile requires $SAFE" >&2
        exit 1
    fi
    mkdir -p "$OVERLAY"
    cp "$SAFE/schild_audit_logger.adb" "$SAFE/schild_config_daemon.adb" \
       "$SAFE/schild_boot_manager.adb" "$OVERLAY/"
    echo "  [RT] private profile: overlaying commercial modules from $SAFE (into $OVERLAY)"
    # Overlay the real Schild_Debug_Render C body: in the private profile the
    # audit bridge runs the honest Read_Event loop over the overlaid
    # Schild_Audit_Logger and fills the buffer with real log lines.
    if [ -f "$SAFE/schild_net_runtime.c" ]; then
        cp "$SAFE/schild_net_runtime.c" "$OBJ/schild_net_runtime.c"
        C_RUNTIME="$OBJ/schild_net_runtime.c"
        echo "  [RT] private profile: overlaying schild_net_runtime.c (real Schild_Debug_Render)"
    fi
else
    echo "  [RT] public profile: stub commercial modules (TCB scaffold)"
fi

# Generate the CSpace slot map (DATA — single source slot_map.toml) before the
# Ada compile so Schild_Sel4_Syscall / Schild_Root_Task / Schild_Bootstrap can
# `with Schild_Slot_Map`.  A duplicate name/offset aborts the build here.
if ! python3 ../../scripts/gen_slot_map.py; then
    echo "  [RT] ERROR: gen_slot_map.py"
    exit 1
fi

echo "  [RT] Building Ada root task..."

# Ada compilation
# Schild_Slot_Map (generated spec-only package; yields an empty elaboration .o).
if ! "$TOOL/gcc" -c --RTS="$(pwd)/../../bare_runtime" -gnat2022 -gnatwa -gnato -gnatVa -g -O0 "${HARDENED_FLAGS[@]}" "${PREFIX_MAP_ADA[@]}" \
    -I"$OBJ" -Isrc \
    -o "$OBJ/schild_slot_map.o" src/schild_slot_map.ads 2>&1; then
    echo "  [RT] ERROR: schild_slot_map.ads"
    exit 1
fi

# SHA-256 compression core (proved) — dependency of HMAC-SHA256; compile first.
if ! "$TOOL/gcc" -c --RTS="$(pwd)/../../bare_runtime" -gnat2022 -gnatwa -gnato -gnatVa -g -O0 "${HARDENED_FLAGS[@]}" "${PREFIX_MAP_ADA[@]}" \
    -I"$OBJ" -Isrc -I../../src -I../../src/03_crypto \
    -o "$OBJ/schild_sha256_compress.o" ../../src/03_crypto/schild_sha256_compress.adb 2>&1; then
    echo "  [RT] ERROR: schild_sha256_compress.adb"
    exit 1
fi

# HMAC-SHA256 lives in ../../src/03_crypto (single source of truth); compile it
# first so its dependents (Boot Manager) can resolve the spec/ALI.
if ! "$TOOL/gcc" -c --RTS="$(pwd)/../../bare_runtime" -gnat2022 -gnatwa -gnato -gnatVa -g -O0 "${HARDENED_FLAGS[@]}" "${PREFIX_MAP_ADA[@]}" \
    -I"$OBJ" -Isrc -I../../src -I../../src/03_crypto \
    -o "$OBJ/schild_hmac_sha256.o" ../../src/03_crypto/schild_hmac_sha256.adb 2>&1; then
    echo "  [RT] ERROR: schild_hmac_sha256.adb"
    exit 1
fi

# C9 health monitor (proved) — dependency of the root task; compile first.
if ! "$TOOL/gcc" -c --RTS="$(pwd)/../../bare_runtime" -gnat2022 -gnatwa -gnato -gnatVa -g -O0 "${HARDENED_FLAGS[@]}" "${PREFIX_MAP_ADA[@]}" \
    -I"$OBJ" -Isrc -I../../src -I../../src/03_crypto \
    -o "$OBJ/schild_health_monitor.o" src/schild_health_monitor.adb 2>&1; then
    echo "  [RT] ERROR: schild_health_monitor.adb"
    exit 1
fi

for src in schild_mls_policy schild_audit_logger schild_config_daemon schild_boot_manager schild_hm_model schild_launch_model schild_watchdog schild_badge_epoch schild_token_bucket schild_passive_dispatcher schild_root_task schild_sel4_syscall schild_sel4_bootinfo schild_net_server schild_elf_loader schild_bootstrap schild_ipc_mr schild_ipc_mr_c schild_crc32 schild_fs_format schild_fs_mount_impl schild_cow_fs; do
    SF="src/${src}.adb"
    [ -f "$OVERLAY/${src}.adb" ] && SF="$OVERLAY/${src}.adb"
    # H67/P5 dedup: the byte-identical twins previously mirrored under
    # tools/sel4/src/ were deleted; resolve each canonical source from its own
    # tree (02_security for the security trio, src/common for the MR + FS-format
    # layer, src/04_userland for the Off mount bridge).
    case "$src" in
      schild_badge_epoch|schild_token_bucket|schild_passive_dispatcher)
        SF="../../src/02_security/${src}.adb" ;;
      schild_ipc_mr|schild_ipc_mr_c|schild_crc32|schild_fs_format)
        SF="../../src/common/${src}.adb" ;;
      schild_fs_mount_impl|schild_cow_fs)
        SF="../../src/04_userland/${src}.adb" ;;
    esac
    if ! "$TOOL/gcc" -c --RTS="$(pwd)/../../bare_runtime" -gnat2022 -gnatwa -gnato -gnatVa -g -O0 "${HARDENED_FLAGS[@]}" "${PREFIX_MAP_ADA[@]}" \
        -I"$OBJ" -I../../arm64/ada -I../../hal/t580 -I../../hal/common -Isrc -I../../src -I../../src/02_security -I../../src/common -I../../src/03_crypto -I../../src/01_hardware -I../../src/04_userland \
        -o "$OBJ/${src}.o" "$SF" 2>&1; then
        echo "  [RT] ERROR: ${src}.adb"
        exit 1
    fi
done

# e1000e + network stack + parsers (Ring 3 NetServer) — from the core tree.
# schild_net_types is a spec-only package (compiled with its dependents).
DRV_INC="-I$OBJ -I../../arm64/ada -I../../hal/t580 -I../../hal/common -Isrc -I../../src -I../../src/01_hardware -I../../src/03_crypto -I../../src/04_userland"
for spec in \
     ../../src/04_userland/schild_net_config \
     ../../src/schild_uart_driver \
     ../../src/01_hardware/schild_pci_scanner \
     ../../src/01_hardware/schild_e1000e \
     ../../src/01_hardware/schild_nvme \
     ../../src/04_userland/schild_arp_handler \
     ../../src/04_userland/schild_ipv4_handler \
     ../../src/04_userland/schild_tcp_handler \
     ../../src/04_userland/schild_udp_handler \
     ../../src/04_userland/schild_http_core \
     ../../src/04_userland/schild_http_server \
     ../../src/04_userland/schild_fs_core \
     ../../src/04_userland/schild_elf_core \
     ../../src/04_userland/schild_schild_fs \
     ../../src/04_userland/schild_net_stack \
     ../../arm64/ada/schild_net_core \
     ../../src/04_userland/schild_net_glue \
     src/schild_fs_server; do
    b="$(basename "$spec")"
    if ! "$TOOL/gcc" -c --RTS="$(pwd)/../../bare_runtime" -gnat2022 -gnatwa -gnato -gnatVa -g -O0 "${HARDENED_FLAGS[@]}" "${PREFIX_MAP_ADA[@]}" \
        $DRV_INC -o "$OBJ/${b}.o" "${spec}.adb" 2>&1; then
        echo "  [RT] ERROR: ${b}.adb"
        exit 1
    fi
done

# C compilation
"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" \
    -c -o "$OBJ/message_info.o" src/message_info.c 2>&1

"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" \
    -c -o "$OBJ/schild_sel4_ipc.o" src/schild_sel4_ipc.c 2>&1

"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" $SELFTEST_CFLAG \
    -c -o "$OBJ/elf_blobs.o" src/elf_blobs.c 2>&1

"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" \
    -c -o "$OBJ/schild_net_runtime.o" "$C_RUNTIME" 2>&1

# ASM compilation
"$TOOL/as" --64 -o "$OBJ/rt_start.o" src/rt_start.S
"$TOOL/as" --64 -o "$OBJ/schild_sel4_syscalls.o" src/schild_sel4_syscalls.S
"$TOOL/as" --64 -o "$OBJ/mls_server.o" src/mls_server.S
"$TOOL/as" --64 -o "$OBJ/config_daemon.o" src/config_daemon.S
"$TOOL/as" --64 -o "$OBJ/netserver.o" src/netserver.S
"$TOOL/as" --64 -o "$OBJ/fs_daemon.o" src/fs_daemon.S
"$TOOL/as" --64 -o "$OBJ/bootstrap.o" src/bootstrap.S

# C compilation (MLS server thread)
"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" $SELFTEST_CFLAG \
    -c -o "$OBJ/mls_server_c.o" src/mls_server.c 2>&1

# C compilation (Config Daemon thread — R3)
"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" $SELFTEST_CFLAG \
    -c -o "$OBJ/config_daemon_c.o" src/config_daemon.c 2>&1

# C compilation (NetServer thread)
"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" $SELFTEST_CFLAG \
    -c -o "$OBJ/netserver_c.o" src/netserver.c 2>&1

# C compilation (mini-bootstrap — root task as ELF-child, Phase A stub)
"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" \
    -c -o "$OBJ/bootstrap_c.o" src/bootstrap.c 2>&1

"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" $SELFTEST_CFLAG \
    -c -o "$OBJ/fs_daemon_c.o" src/fs_daemon.c 2>&1

# H87: build a separate fs_daemon.elf (delivered as a multiboot2 module, NOT
# embedded in root_task.elf — the in-image blob caused a boot loop, round 24).
"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" \
    -c -o "$OBJ/daemon_stubs.o" src/daemon_stubs.c 2>&1
"$TOOL/gcc" -m64 -nostdlib -nostdinc -fno-builtin -std=gnu11 \
    -fno-stack-protector -mno-red-zone -ffreestanding -mgeneral-regs-only "${PREFIX_MAP_C[@]}" \
    -c -o "$OBJ/audit_stub.o" src/audit_stub.c 2>&1

"$TOOL/ld" -T src/daemon_linker.ld -o "$OBJ/fs_daemon.elf" \
    "$OBJ/fs_daemon.o" "$OBJ/fs_daemon_c.o" \
    "$OBJ/schild_mls_policy.o" \
    "$OBJ/schild_fs_server.o" "$OBJ/schild_schild_fs.o" "$OBJ/schild_fs_core.o" "$OBJ/schild_nvme.o" \
    "$OBJ/schild_fs_mount_impl.o" \
    "$OBJ/schild_cow_fs.o" \
    "$OBJ/schild_fs_format.o" \
    "$OBJ/schild_crc32.o" \
    "$OBJ/schild_sel4_ipc.o" "$OBJ/schild_sel4_syscalls.o" "$OBJ/message_info.o" \
    "$OBJ/schild_ipc_mr.o" "$OBJ/schild_ipc_mr_c.o" \
    "$OBJ/schild_net_runtime.o" "$OBJ/schild_sha256_compress.o" "$OBJ/schild_hmac_sha256.o" "$OBJ/schild_pci_scanner.o" \
    "$OBJ/schild_audit_logger.o" "$OBJ/schild_uart_driver.o" \
    "$OBJ/daemon_stubs.o" \
    "$OBJ/audit_stub.o" 2>&1

# H87: build a separate mls_daemon.elf (the MLS policy daemon — no NVMe/DMA).
"$TOOL/ld" -T src/daemon_linker.ld -o "$OBJ/mls_daemon.elf" \
    "$OBJ/mls_server.o" "$OBJ/mls_server_c.o" \
    "$OBJ/schild_mls_policy.o" "$OBJ/schild_config_daemon.o" \
    "$OBJ/schild_sel4_ipc.o" "$OBJ/schild_sel4_syscalls.o" "$OBJ/message_info.o" \
    "$OBJ/schild_ipc_mr.o" "$OBJ/schild_ipc_mr_c.o" \
    "$OBJ/daemon_stubs.o" \
    "$OBJ/audit_stub.o" 2>&1

# H87: build a separate config_daemon.elf (the Junos-style config daemon).
"$TOOL/ld" -T src/daemon_linker.ld -o "$OBJ/config_daemon.elf" \
    "$OBJ/config_daemon.o" "$OBJ/config_daemon_c.o" \
    "$OBJ/schild_mls_policy.o" "$OBJ/schild_config_daemon.o" \
    "$OBJ/schild_sel4_ipc.o" "$OBJ/schild_sel4_syscalls.o" "$OBJ/message_info.o" \
    "$OBJ/schild_ipc_mr.o" "$OBJ/schild_ipc_mr_c.o" \
    "$OBJ/daemon_stubs.o" \
    "$OBJ/audit_stub.o" 2>&1

# H87: build a separate netserver.elf (e1000e + TCP/IP + HTTP; no FS chain —
# Local_FS is a compile-time False, so the static-file branch is removed).
"$TOOL/ld" -T src/daemon_linker.ld -o "$OBJ/netserver.elf" \
    "$OBJ/netserver.o" "$OBJ/netserver_c.o" \
    "$OBJ/schild_net_server.o" "$OBJ/schild_e1000e.o" \
    "$OBJ/schild_arp_handler.o" "$OBJ/schild_ipv4_handler.o" "$OBJ/schild_tcp_handler.o" "$OBJ/schild_udp_handler.o" \
    "$OBJ/schild_http_core.o" "$OBJ/schild_http_server.o" "$OBJ/schild_net_stack.o" "$OBJ/schild_net_config.o" \
    "$OBJ/schild_net_core.o" "$OBJ/schild_net_glue.o" \
    "$OBJ/schild_pci_scanner.o" "$OBJ/schild_net_runtime.o" "$OBJ/schild_sha256_compress.o" "$OBJ/schild_hmac_sha256.o" \
    "$OBJ/schild_mls_policy.o" "$OBJ/schild_config_daemon.o" \
    "$OBJ/schild_sel4_ipc.o" "$OBJ/schild_sel4_syscalls.o" "$OBJ/message_info.o" \
    "$OBJ/schild_ipc_mr.o" "$OBJ/schild_ipc_mr_c.o" \
    "$OBJ/schild_audit_logger.o" "$OBJ/schild_uart_driver.o" \
    "$OBJ/daemon_stubs.o" 2>&1

# H87: embed fs_daemon.elf as a blob (kernel loads it above the kernel region).
# Embed the ELF FILE (not objcopy -O binary) so the loader can parse its header.
"$TOOL/ld" -r -b binary "$OBJ/fs_daemon.elf" -o "$OBJ/fs_daemon_blob.o" 2>&1
"$TOOL/ld" -r -b binary "$OBJ/mls_daemon.elf" -o "$OBJ/mls_daemon_blob.o" 2>&1
"$TOOL/ld" -r -b binary "$OBJ/config_daemon.elf" -o "$OBJ/config_daemon_blob.o" 2>&1
"$TOOL/ld" -r -b binary "$OBJ/netserver.elf" -o "$OBJ/netserver_blob.o" 2>&1

# Link
"$TOOL/ld" -T src/rt_linker.ld -o root_task.elf \
    "$OBJ/rt_start.o" \
    "$OBJ/schild_slot_map.o" \
    "$OBJ/schild_sha256_compress.o" \
    "$OBJ/schild_hmac_sha256.o" \
    "$OBJ/schild_mls_policy.o" \
    "$OBJ/schild_audit_logger.o" \
    "$OBJ/schild_config_daemon.o" \
    "$OBJ/schild_boot_manager.o" \
    "$OBJ/schild_hm_model.o" \
    "$OBJ/schild_launch_model.o" \
    "$OBJ/schild_watchdog.o" \
    "$OBJ/schild_health_monitor.o" \
    "$OBJ/schild_badge_epoch.o" \
    "$OBJ/schild_token_bucket.o" \
    "$OBJ/schild_passive_dispatcher.o" \
    "$OBJ/schild_root_task.o" \
    "$OBJ/schild_sel4_syscall.o" \
    "$OBJ/schild_sel4_bootinfo.o" \
    "$OBJ/schild_ipc_mr.o" \
    "$OBJ/schild_ipc_mr_c.o" \
    "$OBJ/schild_net_server.o" \
    "$OBJ/schild_elf_loader.o" \
    "$OBJ/schild_uart_driver.o" \
    "$OBJ/schild_pci_scanner.o" \
    "$OBJ/schild_e1000e.o" \
    "$OBJ/schild_nvme.o" \
    "$OBJ/schild_arp_handler.o" \
    "$OBJ/schild_ipv4_handler.o" \
    "$OBJ/schild_tcp_handler.o" \
    "$OBJ/schild_udp_handler.o" \
    "$OBJ/schild_http_core.o" \
    "$OBJ/schild_http_server.o" \
    "$OBJ/schild_fs_core.o" \
    "$OBJ/schild_elf_core.o" \
    "$OBJ/schild_schild_fs.o" \
    "$OBJ/schild_net_stack.o" \
    "$OBJ/schild_net_core.o" \
    "$OBJ/schild_net_glue.o" \
    "$OBJ/schild_fs_server.o" \
    "$OBJ/schild_net_config.o" \
    "$OBJ/schild_sel4_syscalls.o" \
    "$OBJ/mls_server.o" \
    "$OBJ/mls_server_c.o" \
    "$OBJ/config_daemon.o" \
    "$OBJ/config_daemon_c.o" \
    "$OBJ/netserver.o" \
    "$OBJ/netserver_c.o" \
    "$OBJ/fs_daemon.o" \
    "$OBJ/fs_daemon_c.o" \
    "$OBJ/message_info.o" \
    "$OBJ/schild_sel4_ipc.o" \
    "$OBJ/schild_net_runtime.o" \
    "$OBJ/elf_blobs.o" \
    "$OBJ/fs_daemon_blob.o" \
    "$OBJ/mls_daemon_blob.o" \
    "$OBJ/config_daemon_blob.o" \
    "$OBJ/netserver_blob.o" 2>&1

echo "  [RT] root_task.elf: $(wc -c < root_task.elf) bytes"

# H87-L (Phase A): embed root_task.elf as a blob and link the mini-bootstrap
# (root task as ELF-child stub). The bootstrap will Load_Elf this blob in Phase B.
"$TOOL/ld" -r -b binary root_task.elf -o "$OBJ/root_task_blob.o" 2>&1
"$TOOL/ld" -T src/rt_linker.ld -o "$OBJ/bootstrap.elf" \
    "$OBJ/bootstrap.o" \
    "$OBJ/schild_slot_map.o" \
    "$OBJ/schild_bootstrap.o" \
    "$OBJ/schild_sha256_compress.o" \
    "$OBJ/schild_hmac_sha256.o" \
    "$OBJ/schild_mls_policy.o" \
    "$OBJ/schild_audit_logger.o" \
    "$OBJ/schild_config_daemon.o" \
    "$OBJ/schild_boot_manager.o" \
    "$OBJ/schild_hm_model.o" \
    "$OBJ/schild_launch_model.o" \
    "$OBJ/schild_watchdog.o" \
    "$OBJ/schild_sel4_syscall.o" \
    "$OBJ/schild_sel4_bootinfo.o" \
    "$OBJ/schild_net_server.o" \
    "$OBJ/schild_elf_loader.o" \
    "$OBJ/schild_uart_driver.o" \
    "$OBJ/schild_pci_scanner.o" \
    "$OBJ/schild_e1000e.o" \
    "$OBJ/schild_nvme.o" \
    "$OBJ/schild_arp_handler.o" \
    "$OBJ/schild_ipv4_handler.o" \
    "$OBJ/schild_tcp_handler.o" \
    "$OBJ/schild_udp_handler.o" \
    "$OBJ/schild_http_core.o" \
    "$OBJ/schild_http_server.o" \
    "$OBJ/schild_fs_core.o" \
    "$OBJ/schild_elf_core.o" \
    "$OBJ/schild_schild_fs.o" \
    "$OBJ/schild_net_stack.o" \
    "$OBJ/schild_net_core.o" \
    "$OBJ/schild_net_glue.o" \
    "$OBJ/schild_fs_server.o" \
    "$OBJ/schild_net_config.o" \
    "$OBJ/schild_sel4_syscalls.o" \
    "$OBJ/message_info.o" \
    "$OBJ/schild_sel4_ipc.o" \
    "$OBJ/schild_ipc_mr.o" \
    "$OBJ/schild_ipc_mr_c.o" \
    "$OBJ/schild_net_runtime.o" \
    "$OBJ/mls_server.o" \
    "$OBJ/mls_server_c.o" \
    "$OBJ/config_daemon.o" \
    "$OBJ/config_daemon_c.o" \
    "$OBJ/netserver.o" \
    "$OBJ/netserver_c.o" \
    "$OBJ/fs_daemon.o" \
    "$OBJ/fs_daemon_c.o" \
    "$OBJ/elf_blobs.o" \
    "$OBJ/fs_daemon_blob.o" \
    "$OBJ/mls_daemon_blob.o" \
    "$OBJ/config_daemon_blob.o" \
    "$OBJ/netserver_blob.o" \
    "$OBJ/bootstrap_c.o" \
    "$OBJ/root_task_blob.o" 2>&1

# Post-build path sanitization: strip host-absolute paths from root-task artifacts.
bash ../../scripts/sanitize_paths.sh || true
