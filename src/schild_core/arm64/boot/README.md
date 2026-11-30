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
