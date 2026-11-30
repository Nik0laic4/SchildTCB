# GENET (Pi 4) — загрузка без ручного `tftp`/`go`

Цель: чтобы U-Boot сам загружал `sel4test-driver-image-arm-bcm2711` и запускал
его (`go 0x10000000`), без прерывания автозагрузки.

## Вариант A — `boot.scr` на FAT-разделе SSD (distro_bootcmd)

U-Boot `distro_bootcmd` сканирует USB/SSD на предмет `boot.scr`/`boot.scr.uimg`.
Положите `boot.scr` (этот каталог) в корень FAT-раздела загрузки (SSD):

```
mount /dev/sdX1 /mnt        # FAT-раздел SSD, когда он подключён к ноутбуку
cp boot.scr /mnt/
umount /mnt
```

Либо скомпилированный образ (опционально):

```
mkimage -T script -C none -n "Schild TCB boot" -d boot.scr boot.scr.uimg
cp boot.scr.uimg /mnt/
```

Скрипт делает `setenv ipaddr/serverip` + `tftp` + `go`.

## Вариант B — DHCP bootfile (boot_net, без записи на SSD)

U-Boot `boot_net` делает `dhcp` → `tftp $bootfile` → `boot`. Достаточно, чтобы
DHCP-сервер отдал `next-server` (option 66) и `filename` (option 67):

```
sudo dnsmasq --interface=enp0s31f6 --bind-interfaces \
  --dhcp-range=192.168.4.100,192.168.4.200,12h \
  --dhcp-option=3,192.168.4.1 \
  --dhcp-option=6,192.168.4.1 \
  --dhcp-option=66,192.168.4.1 \
  --dhcp-option=67,"sel4test-driver-image-arm-bcm2711" \
  --enable-tftp --tftp-root=/tmp/sel4arm/build/images
```

(вариант B требует, чтобы `boot_targets`/`bootcmd` U-Boot включал `dhcp`/`boot_net`.)

## Статус (2026-11-30) — что проверено на Pi 4

- **`boot.scr` (вариант A):** U-Boot «bootstd» (Pi 4, `bootcmd=bootflow scan`,
  `boot_targets=mmc usb pxe dhcp`) **не** подхватывает скрипт — bootmeth «script»
  в этом билде не включён (в логе только `efi_mgr` → `pxe`).
- **PXE (вариант B):** `pxelinux.cfg/default` находится (`pxe get`), но `pxe boot`
  идёт в `bootm` над Legacy-образом → `Bad Header Checksum`; `booti` на raw-бинарнике
  → `Bad Linux ARM64 Image magic!` (elfloader — не Linux Image). Легаси-`bootm` для
  AArch64 в этом U-Boot фактически не применим к нашему raw-образу.
- **Вывод:** надёжнее грузить **в обход U-Boot** — через firmware (`config.txt`), либо
  пересобрать U-Boot с `CONFIG_BOOTMETH_SCRIPT=y` (тогда `boot.scr` заработает).

### Вариант C — firmware (`config.txt`) без U-Boot

`config.txt` на FAT-разделе:

```
arm_64bit=1
kernel=sel4test-driver-image-arm-bcm2711
# для ARM64 firmware грузит на 0x80000; elfloader слинкован на 0x10000000,
# поэтому нужен kernel_address (проверить поддержку на Pi 4):
kernel_address=0x10000000
```

(elfloader не позиционно-независим: LOAD-сегмент на `0x10000000`, entry там же.)
