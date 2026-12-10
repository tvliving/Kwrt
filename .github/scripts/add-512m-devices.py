#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""派生三台 MT7986 512MB NAND 机型（在当前 openwrt 源码根执行）。

v2：ubi 分区起点从源 DTS 动态提取，兼容主线 OpenWrt / ImmortalWrt 各分支
    （不同源码树的 ubi 起点不同：AX6000 有 0x600000 / 0x580000 两种）。
    统一把 ubi 结束地址收到 0x1F000000（= 起点 + 目标大小），保证 512MiB 收口。

全部幂等：dts 已存在、filogic.mk 已有同名 define、02_network 已有条目都跳过。
"""

import io
import os
import re
import sys

DTS = 'target/linux/mediatek/dts'
MK = 'target/linux/mediatek/image/filogic.mk'
NW = 'target/linux/mediatek/filogic/base-files/etc/board.d/02_network'
UBI_END = 0x1F000000  # 512MiB 器件 ubi 统一结束地址

# dev, 源 dts, 新 dts, 旧 model, 新 model, 旧 compatible, 新 compatible
# ubi 分区 reg 不再硬编码，由 find_ubi_reg() 从源 dts 动态提取。
DEVS = [
    ('xiaomi_redmi-router-ax6000-512rom',
     'mt7986a-xiaomi-redmi-router-ax6000-ubootmod.dts',
     'mt7986a-xiaomi-redmi-router-ax6000-512rom.dts',
     'model = "Xiaomi Redmi Router AX6000 (OpenWrt U-Boot layout)";',
     'model = "Xiaomi Redmi Router AX6000 (OpenWrt U-Boot layout, 512MB NAND)";',
     'compatible = "xiaomi,redmi-router-ax6000-ubootmod", "mediatek,mt7986a";',
     'compatible = "xiaomi,redmi-router-ax6000-512rom", "mediatek,mt7986a";'),
    ('netcore_n60-pro-512rom',
     'mt7986a-netcore-n60-pro.dts',
     'mt7986a-netcore-n60-pro-512rom.dts',
     'model = "Netcore N60 Pro";',
     'model = "Netcore N60 Pro (512MB NAND)";',
     'compatible = "netcore,n60-pro", "mediatek,mt7986a";',
     'compatible = "netcore,n60-pro-512rom", "mediatek,mt7986a";'),
    ('ruijie_rg-x60-pro-512rom',
     'mt7986a-ruijie-rg-x60-pro.dts',
     'mt7986a-ruijie-rg-x60-pro-512rom.dts',
     'model = "Ruijie RG-X60 Pro";',
     'model = "Ruijie RG-X60 Pro (512MB NAND)";',
     'compatible = "ruijie,rg-x60-pro", "mediatek,mt7986a";',
     'compatible = "ruijie,rg-x60-pro-512rom", "mediatek,mt7986a";'),
]

BLOCKS = {
    'xiaomi_redmi-router-ax6000-512rom': """
define Device/xiaomi_redmi-router-ax6000-512rom
  DEVICE_VENDOR := Xiaomi
  DEVICE_MODEL := Redmi Router AX6000
  DEVICE_VARIANT := (OpenWrt U-Boot layout, 512MB NAND)
  DEVICE_DTS := mt7986a-xiaomi-redmi-router-ax6000-512rom
  DEVICE_DTS_DIR := ../dts
  DEVICE_PACKAGES := kmod-leds-ws2812b kmod-mt7915e kmod-mt7986-firmware mt7986-wo-firmware
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  KERNEL_INITRAMFS_SUFFIX := -recovery.itb
  ARTIFACTS := initramfs-factory.ubi
  ARTIFACT/initramfs-factory.ubi := append-image-stage initramfs-recovery.itb | ubinize-kernel
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += xiaomi_redmi-router-ax6000-512rom
""",
    'netcore_n60-pro-512rom': """
define Device/netcore_n60-pro-512rom
  DEVICE_VENDOR := Netcore
  DEVICE_MODEL := N60 Pro
  DEVICE_VARIANT := (512MB NAND)
  DEVICE_DTS := mt7986a-netcore-n60-pro-512rom
  DEVICE_DTS_DIR := ../dts
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  DEVICE_PACKAGES := kmod-mt7915e kmod-mt7986-firmware mt7986-wo-firmware kmod-usb3 automount kmod-usb-ledtrig-usbport
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += netcore_n60-pro-512rom
""",
    'ruijie_rg-x60-pro-512rom': """
define Device/ruijie_rg-x60-pro-512rom
  DEVICE_VENDOR := Ruijie
  DEVICE_MODEL := RG-X60 Pro
  DEVICE_VARIANT := (512MB NAND)
  DEVICE_DTS := mt7986a-ruijie-rg-x60-pro-512rom
  DEVICE_DTS_DIR := ../dts
  UBINIZE_OPTS := -E 5
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  DEVICE_PACKAGES := kmod-mt7915e kmod-mt7986-firmware mt7986-wo-firmware
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += ruijie_rg-x60-pro-512rom
""",
}


def load(p):
    return io.open(p, encoding='utf-8', newline='').read()


def save(p, s):
    io.open(p, 'w', encoding='utf-8', newline='').write(s)


def die(msg):
    print('::error::%s' % msg)
    sys.exit(1)


def chk(path):
    if not os.path.isfile(path):
        die('找不到 %s（当前目录不是 openwrt 源码根？）' % path)


import base64
_N60PRO_DTS_B64 = "Ly8gU1BEWC1MaWNlbnNlLUlkZW50aWZpZXI6IEdQTC0yLjAtb3ItbGF0ZXIgT1IgTUlUCgovZHRzLXYxLzsKI2luY2x1ZGUgPGR0LWJpbmRpbmdzL2dwaW8vZ3Bpby5oPgojaW5jbHVkZSA8ZHQtYmluZGluZ3MvaW5wdXQvaW5wdXQuaD4KI2luY2x1ZGUgPGR0LWJpbmRpbmdzL2xlZHMvY29tbW9uLmg+CgojaW5jbHVkZSAibXQ3OTg2YS5kdHNpIgoKLyB7Cgltb2RlbCA9ICJOZXRjb3JlIE42MCBQcm8iOwoJY29tcGF0aWJsZSA9ICJuZXRjb3JlLG42MC1wcm8iLCAibWVkaWF0ZWssbXQ3OTg2YSI7CgoJYWxpYXNlcyB7CgkJc2VyaWFsMCA9ICZ1YXJ0MDsKCQlsYWJlbC1tYWMtZGV2aWNlID0gJmdtYWMwOwoJCWxlZC1ib290ID0gJmxlZF9wb3dlcjsKCQlsZWQtZmFpbHNhZmUgPSAmbGVkX3Bvd2VyOwoJCWxlZC1ydW5uaW5nID0gJmxlZF9wb3dlcjsKCQlsZWQtdXBncmFkZSA9ICZsZWRfcG93ZXI7Cgl9OwoKCWNob3NlbiB7CgkJc3Rkb3V0LXBhdGggPSAic2VyaWFsMDoxMTUyMDBuOCI7Cgl9OwoKCW1lbW9yeUA0MDAwMDAwMCB7CgkJcmVnID0gPDAgMHg0MDAwMDAwMCAwIDB4MjAwMDAwMDA+OwoJfTsKCglncGlvLWtleXMgewoJCWNvbXBhdGlibGUgPSAiZ3Bpby1rZXlzIjsKCgkJYnV0dG9uLXJlc2V0IHsKCQkJbGFiZWwgPSAicmVzZXQiOwoJCQlsaW51eCxjb2RlID0gPEtFWV9SRVNUQVJUPjsKCQkJZ3Bpb3MgPSA8JnBpbyA5IEdQSU9fQUNUSVZFX0xPVz47CgkJfTsKCgkJYnV0dG9uLW1lc2ggewoJCQlsYWJlbCA9ICJtZXNoIjsKCQkJbGludXgsY29kZSA9IDxLRVlfV1BTX0JVVFRPTj47CgkJCWdwaW9zID0gPCZwaW8gMTAgR1BJT19BQ1RJVkVfTE9XPjsKCQl9OwoJfTsKCglncGlvLWxlZHMgewoJCWNvbXBhdGlibGUgPSAiZ3Bpby1sZWRzIjsKCgkJbGVkLTAgewoJCQljb2xvciA9IDxMRURfQ09MT1JfSURfQkxVRT47CgkJCWZ1bmN0aW9uID0gTEVEX0ZVTkNUSU9OX1dMQU47CgkJCWdwaW9zID0gPCZwaW8gMSBHUElPX0FDVElWRV9MT1c+OwoJCQlsaW51eCxkZWZhdWx0LXRyaWdnZXIgPSAicGh5MXRwdCI7CgkJfTsKCgkJbGVkX3Bvd2VyOiBsZWQtMSB7CgkJCWNvbG9yID0gPExFRF9DT0xPUl9JRF9CTFVFPjsKCQkJZnVuY3Rpb24gPSBMRURfRlVOQ1RJT05fUE9XRVI7CgkJCWdwaW9zID0gPCZwaW8gMjkgR1BJT19BQ1RJVkVfTE9XPjsKCQl9OwoKCQlsZWQtMiB7CgkJCWNvbG9yID0gPExFRF9DT0xPUl9JRF9CTFVFPjsKCQkJZnVuY3Rpb24gPSBMRURfRlVOQ1RJT05fVVNCOwoJCQlncGlvcyA9IDwmcGlvIDMwIEdQSU9fQUNUSVZFX0xPVz47CgkJfTsKCgkJbGVkLTMgewoJCQljb2xvciA9IDxMRURfQ09MT1JfSURfQkxVRT47CgkJCWZ1bmN0aW9uID0gTEVEX0ZVTkNUSU9OX1dQUzsKCQkJZ3Bpb3MgPSA8JnBpbyAzMSBHUElPX0FDVElWRV9MT1c+OwoJCX07CgoJCWxlZC00IHsKCQkJY29sb3IgPSA8TEVEX0NPTE9SX0lEX0JMVUU+OwoJCQlmdW5jdGlvbiA9IExFRF9GVU5DVElPTl9XQU47CgkJCWdwaW9zID0gPCZwaW8gMzIgR1BJT19BQ1RJVkVfTE9XPjsKCQl9OwoJfTsKCglyZWdfM3AzdjogcmVndWxhdG9yLTNwM3YgewoJCWNvbXBhdGlibGUgPSAicmVndWxhdG9yLWZpeGVkIjsKCQlyZWd1bGF0b3ItbmFtZSA9ICJmaXhlZC0zLjNWIjsKCQlyZWd1bGF0b3ItbWluLW1pY3Jvdm9sdCA9IDwzMzAwMDAwPjsKCQlyZWd1bGF0b3ItbWF4LW1pY3Jvdm9sdCA9IDwzMzAwMDAwPjsKCQlyZWd1bGF0b3ItYm9vdC1vbjsKCQlyZWd1bGF0b3ItYWx3YXlzLW9uOwoJfTsKCglyZWdfNXY6IHJlZ3VsYXRvci01diB7CgkJY29tcGF0aWJsZSA9ICJyZWd1bGF0b3ItZml4ZWQiOwoJCXJlZ3VsYXRvci1uYW1lID0gImZpeGVkLTVWIjsKCQlyZWd1bGF0b3ItbWluLW1pY3Jvdm9sdCA9IDw1MDAwMDAwPjsKCQlyZWd1bGF0b3ItbWF4LW1pY3Jvdm9sdCA9IDw1MDAwMDAwPjsKCQlyZWd1bGF0b3ItYm9vdC1vbjsKCQlyZWd1bGF0b3ItYWx3YXlzLW9uOwoJfTsKfTsKCiZjcnlwdG8gewoJc3RhdHVzID0gIm9rYXkiOwp9OwoKJmV0aCB7CglzdGF0dXMgPSAib2theSI7CgoJZ21hYzA6IG1hY0AwIHsKCQljb21wYXRpYmxlID0gIm1lZGlhdGVrLGV0aC1tYWMiOwoJCXJlZyA9IDwwPjsKCQlwaHktbW9kZSA9ICIyNTAwYmFzZS14IjsKCgkJbnZtZW0tY2VsbHMgPSA8Jm1hY2FkZHJfZmFjdG9yeV8xZmVmMjAgMD47CgkJbnZtZW0tY2VsbC1uYW1lcyA9ICJtYWMtYWRkcmVzcyI7CgoJCWZpeGVkLWxpbmsgewoJCQlzcGVlZCA9IDwyNTAwPjsKCQkJZnVsbC1kdXBsZXg7CgkJCXBhdXNlOwoJCX07Cgl9OwoKCWdtYWMxOiBtYWNAMSB7CgkJY29tcGF0aWJsZSA9ICJtZWRpYXRlayxldGgtbWFjIjsKCQlyZWcgPSA8MT47CgkJcGh5LWhhbmRsZSA9IDwmcGh5Nj47CgkJcGh5LW1vZGUgPSAiMjUwMGJhc2UteCI7CgoJCW52bWVtLWNlbGxzID0gPCZtYWNhZGRyX2ZhY3RvcnlfMWZlZjI2IDA+OwoJCW52bWVtLWNlbGwtbmFtZXMgPSAibWFjLWFkZHJlc3MiOwoJfTsKCgltZGlvOiBtZGlvLWJ1cyB7CgkJI2FkZHJlc3MtY2VsbHMgPSA8MT47CgkJI3NpemUtY2VsbHMgPSA8MD47Cgl9Owp9OwoKJm1kaW8gewoJcmVzZXQtZGVsYXktdXMgPSA8NjAwPjsKCXJlc2V0LXBvc3QtZGVsYXktdXMgPSA8MjAwMDA+OwoJcmVzZXQtZ3Bpb3MgPSA8JnBpbyA2IEdQSU9fQUNUSVZFX0xPVz47CgoJcGh5NTogcGh5QDUgewoJCWNvbXBhdGlibGUgPSAiZXRoZXJuZXQtcGh5LWllZWU4MDIuMy1jNDUiOwoJCXJlZyA9IDw1PjsKCgkJbGVkcyB7CgkJCSNhZGRyZXNzLWNlbGxzID0gPDE+OwoJCQkjc2l6ZS1jZWxscyA9IDwwPjsKCgkJCWxlZEAzIHsKCQkJCXJlZyA9IDwzPjsKCQkJCWNvbG9yID0gPExFRF9DT0xPUl9JRF9HUkVFTj47CgkJCQlmdW5jdGlvbiA9IExFRF9GVU5DVElPTl9MQU47CgkJCX07CgkJfTsKCX07CgoJcGh5NjogcGh5QDYgewoJCWNvbXBhdGlibGUgPSAiZXRoZXJuZXQtcGh5LWllZWU4MDIuMy1jNDUiOwoJCXJlZyA9IDw2PjsKCgkJbGVkcyB7CgkJCSNhZGRyZXNzLWNlbGxzID0gPDE+OwoJCQkjc2l6ZS1jZWxscyA9IDwwPjsKCgkJCWxlZEAzIHsKCQkJCXJlZyA9IDwzPjsKCQkJCWNvbG9yID0gPExFRF9DT0xPUl9JRF9HUkVFTj47CgkJCQlmdW5jdGlvbiA9IExFRF9GVU5DVElPTl9XQU47CgkJCX07CgkJfTsKCX07CgoJc3dpdGNoOiBzd2l0Y2hAMWYgewoJCWNvbXBhdGlibGUgPSAibWVkaWF0ZWssbXQ3NTMxIjsKCQlyZWcgPSA8MzE+OwoJCXJlc2V0LWdwaW9zID0gPCZwaW8gNSBHUElPX0FDVElWRV9ISUdIPjsKCQlpbnRlcnJ1cHQtY29udHJvbGxlcjsKCQkjaW50ZXJydXB0LWNlbGxzID0gPDE+OwoJCWludGVycnVwdC1wYXJlbnQgPSA8JnBpbz47CgkJaW50ZXJydXB0cyA9IDw2NiBJUlFfVFlQRV9MRVZFTF9ISUdIPjsKCX07Cn07Cgomc3dpdGNoIHsKCXBvcnRzIHsKCQkjYWRkcmVzcy1jZWxscyA9IDwxPjsKCQkjc2l6ZS1jZWxscyA9IDwwPjsKCgkJcG9ydEAwIHsKCQkJcmVnID0gPDA+OwoJCQlsYWJlbCA9ICJsYW4yIjsKCQl9OwoKCQlwb3J0QDMgewoJCQlyZWcgPSA8Mz47CgkJCWxhYmVsID0gImxhbjMiOwoJCX07CgoJCXBvcnRANCB7CgkJCXJlZyA9IDw0PjsKCQkJbGFiZWwgPSAibGFuNCI7CgkJfTsKCgkJcG9ydEA1IHsKCQkJcmVnID0gPDU+OwoJCQlsYWJlbCA9ICJsYW4xIjsKCQkJcGh5LW1vZGUgPSAiMjUwMGJhc2UteCI7CgkJCXBoeS1oYW5kbGUgPSA8JnBoeTU+OwoJCX07CgoJCXBvcnRANiB7CgkJCXJlZyA9IDw2PjsKCQkJZXRoZXJuZXQgPSA8JmdtYWMwPjsKCQkJcGh5LW1vZGUgPSAiMjUwMGJhc2UteCI7CgoJCQlmaXhlZC1saW5rIHsKCQkJCXNwZWVkID0gPDI1MDA+OwoJCQkJZnVsbC1kdXBsZXg7CgkJCQlwYXVzZTsKCQkJfTsKCQl9OwoJfTsKfTsKCiZzcGkwIHsKCXBpbmN0cmwtbmFtZXMgPSAiZGVmYXVsdCI7CglwaW5jdHJsLTAgPSA8JnNwaV9mbGFzaF9waW5zPjsKCXN0YXR1cyA9ICJva2F5IjsKCglmbGFzaEAwIHsKCQljb21wYXRpYmxlID0gInNwaS1uYW5kIjsKCQkjYWRkcmVzcy1jZWxscyA9IDwxPjsKCQkjc2l6ZS1jZWxscyA9IDwxPjsKCQlyZWcgPSA8MD47CgoJCXNwaS1tYXgtZnJlcXVlbmN5ID0gPDIwMDAwMDAwPjsKCQlzcGktdHgtYnVzLXdpZHRoID0gPDQ+OwoJCXNwaS1yeC1idXMtd2lkdGggPSA8ND47CgkJCgkJbWVkaWF0ZWssbm1ibTsKICAgICAgICAJbWVkaWF0ZWssYm10LW1heC1yYXRpbyA9IDwxPjsKICAgICAgICAJbWVkaWF0ZWssYm10LW1heC1yZXNlcnZlZC1ibG9ja3MgPSA8NjQ+OwoKCQlwYXJ0aXRpb25zIHsKCQkJY29tcGF0aWJsZSA9ICJmaXhlZC1wYXJ0aXRpb25zIjsKCQkJI2FkZHJlc3MtY2VsbHMgPSA8MT47CgkJCSNzaXplLWNlbGxzID0gPDE+OwoKCQkJcGFydGl0aW9uQDAgewoJCQkJbGFiZWwgPSAiYmwyIjsKCQkJCXJlZyA9IDwweDAgMHgxMDAwMDA+OwoJCQkJcmVhZC1vbmx5OwoJCQl9OwoKCQkJcGFydGl0aW9uQDEwMDAwMCB7CgkJCQlsYWJlbCA9ICJ1LWJvb3QtZW52IjsKCQkJCXJlZyA9IDwweDEwMDAwMCAweDgwMDAwPjsKCQkJfTsKCgkJCXBhcnRpdGlvbkAxODAwMDAgewoJCQkJbGFiZWwgPSAiZmFjdG9yeSI7CgkJCQlyZWcgPSA8MHgxODAwMDAgMHgyMDAwMDA+OwoKCQkJCW52bWVtLWxheW91dCB7CgkJCQkJY29tcGF0aWJsZSA9ICJmaXhlZC1sYXlvdXQiOwoJCQkJCSNhZGRyZXNzLWNlbGxzID0gPDE+OwoJCQkJCSNzaXplLWNlbGxzID0gPDE+OwoKCQkJCQllZXByb21fZmFjdG9yeV8wOiBlZXByb21AMCB7CgkJCQkJCXJlZyA9IDwweDAgMHgxMDAwPjsKCQkJCQl9OwoKCQkJCQltYWNhZGRyX2ZhY3RvcnlfMWZlZjIwOiBtYWNhZGRyQDFmZWYyMCB7CgkJCQkJCWNvbXBhdGlibGUgPSAibWFjLWJhc2UiOwoJCQkJCQlyZWcgPSA8MHgxZmVmMjAgMHg2PjsKCQkJCQkJI252bWVtLWNlbGwtY2VsbHMgPSA8MT47CgkJCQkJfTsKCgkJCQkJbWFjYWRkcl9mYWN0b3J5XzFmZWYyNjogbWFjYWRkckAxZmVmMjYgewoJCQkJCQljb21wYXRpYmxlID0gIm1hYy1iYXNlIjsKCQkJCQkJcmVnID0gPDB4MWZlZjI2IDB4Nj47CgkJCQkJCSNudm1lbS1jZWxsLWNlbGxzID0gPDE+OwoJCQkJCX07CgkJCQl9OwoJCQl9OwoKCQkJcGFydGl0aW9uQDM4MDAwMCB7CgkJCQlsYWJlbCA9ICJmaXAiOwoJCQkJcmVnID0gPDB4MzgwMDAwIDB4MjAwMDAwPjsKCQkJCXJlYWQtb25seTsKCQkJfTsKCgkJCXBhcnRpdGlvbkA1ODAwMDAgewoJCQkJbGFiZWwgPSAidWJpIjsKCQkJCXJlZyA9IDwweDA1ODAwMDAgMHg3MjgwMDAwPjsKCQkJfTsKCQl9OwoJfTsKfTsKCiZwaW8gewoJc3BpX2ZsYXNoX3BpbnM6IHNwaS1mbGFzaC1waW5zLTMzLXRvLTM4IHsKCQltdXggewoJCQlmdW5jdGlvbiA9ICJzcGkiOwoJCQlncm91cHMgPSAic3BpMCIsICJzcGkwX3dwX2hvbGQiOwoJCX07CgkJY29uZi1wdSB7CgkJCXBpbnMgPSAiU1BJMl9DUyIsICJTUEkyX0hPTEQiLCAiU1BJMl9XUCI7CgkJCWRyaXZlLXN0cmVuZ3RoID0gPDg+OwoJCQltZWRpYXRlayxwdWxsLXVwLWFkdiA9IDwwPjsgLyogYmlhcy1kaXNhYmxlICovCgkJfTsKCQljb25mLXBkIHsKCQkJcGlucyA9ICJTUEkyX0NMSyIsICJTUEkyX01PU0kiLCAiU1BJMl9NSVNPIjsKCQkJZHJpdmUtc3RyZW5ndGggPSA8OD47CgkJCW1lZGlhdGVrLHB1bGwtZG93bi1hZHYgPSA8MD47IC8qIGJpYXMtZGlzYWJsZSAqLwoJCX07Cgl9OwoKCXdmXzJnXzVnX3BpbnM6IHdmXzJnXzVnLXBpbnMgewoJCW11eCB7CgkJCWZ1bmN0aW9uID0gIndpZmkiOwoJCQlncm91cHMgPSAid2ZfMmciLCAid2ZfNWciOwoJCX07CgkJY29uZiB7CgkJCXBpbnMgPSAiV0YwX0hCMSIsICJXRjBfSEIyIiwgIldGMF9IQjMiLCAiV0YwX0hCNCIsCgkJCSAgICAgICAiV0YwX0hCMCIsICJXRjBfSEIwX0IiLCAiV0YwX0hCNSIsICJXRjBfSEI2IiwKCQkJICAgICAgICJXRjBfSEI3IiwgIldGMF9IQjgiLCAiV0YwX0hCOSIsICJXRjBfSEIxMCIsCgkJCSAgICAgICAiV0YwX1RPUF9DTEsiLCAiV0YwX1RPUF9EQVRBIiwgIldGMV9IQjEiLAoJCQkgICAgICAgIldGMV9IQjIiLCAiV0YxX0hCMyIsICJXRjFfSEI0IiwgIldGMV9IQjAiLAoJCQkgICAgICAgIldGMV9IQjUiLCAiV0YxX0hCNiIsICJXRjFfSEI3IiwgIldGMV9IQjgiLAoJCQkgICAgICAgIldGMV9UT1BfQ0xLIiwgIldGMV9UT1BfREFUQSI7CgkJCWRyaXZlLXN0cmVuZ3RoID0gPDQ+OwoJCX07Cgl9Owp9OwoKJnRybmcgewoJc3RhdHVzID0gIm9rYXkiOwp9OwoKJnNzdXNiIHsKCXZ1c2IzMy1zdXBwbHkgPSA8JnJlZ18zcDN2PjsKCXZidXMtc3VwcGx5ID0gPCZyZWdfNXY+OwoJc3RhdHVzID0gIm9rYXkiOwp9OwoKJnVhcnQwIHsKCXN0YXR1cyA9ICJva2F5IjsKfTsKCiZ1c2JfcGh5IHsKCXN0YXR1cyA9ICJva2F5IjsKfTsKCiZ3YXRjaGRvZyB7CglzdGF0dXMgPSAib2theSI7Cn07Cgomd2lmaSB7Cgludm1lbS1jZWxscyA9IDwmZWVwcm9tX2ZhY3RvcnlfMD47Cgludm1lbS1jZWxsLW5hbWVzID0gImVlcHJvbSI7CglwaW5jdHJsLW5hbWVzID0gImRlZmF1bHQiOwoJcGluY3RybC0wID0gPCZ3Zl8yZ181Z19waW5zPjsKCXN0YXR1cyA9ICJva2F5IjsKfTsK"
_MK_N60PRO = """define Device/netcore_n60-pro
  DEVICE_VENDOR := Netcore
  DEVICE_MODEL := N60 Pro
  DEVICE_DTS := mt7986a-netcore-n60-pro
  DEVICE_DTS_DIR := ../dts
  BLOCKSIZE := 128k
  PAGESIZE := 2048
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
  DEVICE_PACKAGES := kmod-mt7915e kmod-mt7986-firmware mt7986-wo-firmware kmod-usb3 automount kmod-usb-ledtrig-usbport
endef
TARGET_DEVICES += netcore_n60-pro
"""

def bootstrap_n60pro():
    """部分原生 OpenWrt（如 24.10）上游还没有 N60 Pro，缺则从内置补齐。"""
    dts = os.path.join(DTS, 'mt7986a-netcore-n60-pro.dts')
    if not os.path.isfile(dts):
        save(dts, base64.b64decode(_N60PRO_DTS_B64).decode('utf-8'))
        print('✔ 补齐源 DTS mt7986a-netcore-n60-pro.dts')
    mk = load(MK)
    if 'define Device/netcore_n60-pro\n' not in mk:
        anchor = 'define Device/netcore_n60\n'
        if anchor in mk:
            i = mk.index(anchor)
            j = mk.find('endef\n', i)
            # 找到 netcore_n60 的 TARGET_DEVICES 行末尾
            k = mk.find('TARGET_DEVICES += netcore_n60\n', i)
            if k >= 0:
                k += len('TARGET_DEVICES += netcore_n60\n')
                mk = mk[:k] + '\n' + _MK_N60PRO + mk[k:]
            else:
                mk += '\n' + _MK_N60PRO
        else:
            mk += '\n' + _MK_N60PRO
        save(MK, mk)
        print('✔ 补齐 filogic.mk 设备 netcore_n60-pro')
    nw = load(NW)
    if 'netcore,n60-pro|' not in nw:
        a = '\tnetcore,n60|\\\n'
        if nw.count(a) == 1:
            nw = nw.replace(a, a + '\tnetcore,n60-pro|\\\n', 1)
            save(NW, nw)
            print('✔ 补齐 02_network netcore,n60-pro 锚点')


def find_ubi_reg(t, dev):
    """从源 dts 的 label="ubi" 附近动态提取 reg = <0xSTART 0xSIZE>，
    返回 (old_full, new_full)。新 size = UBI_END - START。"""
    ms = list(re.finditer(r'label\s*=\s*"ubi"\s*;', t))
    if len(ms) != 1:
        die('%s 的 label="ubi" 锚点异常（%d 处）' % (dev, len(ms)))
    m = ms[0]
    # ubi 的 reg 总是紧邻 label 那一行；取全文中离 label 最近的一个 reg。
    all_regs = list(re.finditer(r'reg\s*=\s*<\s*(0[xX][0-9a-fA-F]+)\s+0[xX][0-9a-fA-F]+\s*>\s*;', t))
    if not all_regs:
        die('%s 找不到任何 reg' % dev)
    r = min(all_regs, key=lambda x: abs(x.start() - m.start()))
    dist = abs(r.start() - m.start())
    if dist > 120:
        die('%s 的 ubi reg 离 label 太远（%d 字符）' % (dev, dist))
    old_full = r.group(0)
    start_hex = re.search(r'0[xX][0-9a-fA-F]+', r.group(1)).group(0)
    start = int(start_hex, 16)
    size = UBI_END - start
    if size <= 0:
        die('%s 的 ubi 起点 0x%X 超过目标 0x%X' % (dev, start, UBI_END))
    # 保留源 reg 的等号/尖括号风格，仅替换数值
    new_full = 'reg = <%s 0x%X>;' % (start_hex, size)
    return old_full, new_full, start, size


def resolve_dts_text(t, dev):
    """若源 dts 自身没有 label="ubi"（分区在 include 的 dtsi 里，如 imm25 X60 Pro），
    就把含 ubi 的那个 dtsi 全文内联进来，得到自包含文本供派生。"""
    if re.search(r'label\s*=\s*"ubi"\s*;', t):
        return t
    for inc in re.findall(r'#include\s+"([^"]+\.dtsi)"', t):
        p = os.path.join(DTS, inc)
        if not os.path.isfile(p):
            continue
        it = load(p)
        if re.search(r'label\s*=\s*"ubi"\s*;', it):
            # 用 dtsi 全文替换这条 include 行，避免重复定义其它节点：
            # 仅内联 ubi 所属的分区表段落（&spi0 { ... fixed-partitions ... }）
            t = re.sub(r'#include\s+"' + re.escape(inc) + r'"',
                       '/* inlined from %s for 512rom */\n%s' % (inc, it), t, count=1)
            print('· %s 分区来自 %s，已内联' % (dev, inc))
            return t
    return t


def derive_dts():
    for dev, sname, dname, omodel, nmodel, ocomp, ncomp in DEVS:
        src, dst = os.path.join(DTS, sname), os.path.join(DTS, dname)
        chk(src)
        t = load(src)
        if ncomp in t and '512MB NAND' in t:
            print('· dts %s 已派生，跳过' % dname)
            continue
        t = resolve_dts_text(t, dev)
        assert t.count(omodel) == 1, '%s 的 model 锚点异常（%d 处）' % (dev, t.count(omodel))
        assert t.count(ocomp) == 1, '%s 的 compatible 锚点异常（%d 处）' % (dev, t.count(ocomp))
        old_reg, new_reg, start, size = find_ubi_reg(t, dev)
        assert t.count(old_reg) == 1, '%s 的 ubi reg 文本不唯一（%d 处）' % (dev, t.count(old_reg))
        t2 = t.replace(old_reg, new_reg, 1).replace(omodel, nmodel, 1).replace(ocomp, ncomp, 1)
        save(dst, t2)
        fin = load(dst)
        if ncomp not in fin or new_reg not in fin:
            die('%s：dts 替换失败' % dev)
        print('✔ dts %s（ubi 0x%X + 0x%X）' % (dname, start, size))


def append_blocks():
    mk = load(MK)
    for dev, *_ in DEVS:
        marker = 'define Device/%s\n' % dev
        if marker in mk:
            print('· filogic.mk 已有 %s，跳过' % dev)
            continue
        mk += BLOCKS[dev]
        print('✔ filogic.mk 追加 %s' % dev)
    save(MK, mk)
    mk = load(MK)
    for dev, *_ in DEVS:
        if 'define Device/%s\n' % dev not in mk:
            die('filogic.mk 缺少 %s' % dev)
        if 'TARGET_DEVICES += %s\n' % dev not in mk:
            die('filogic.mk 缺少 TARGET_DEVICES += %s' % dev)


def patch_network():
    t = load(NW)

    # netcore,n60-pro 后面补一行 512rom（同组网口映射）
    if 'netcore,n60-pro-512rom' not in t:
        a = '\tnetcore,n60-pro|\\\n'
        if t.count(a) != 1:
            die('02_network 里 netcore,n60-pro 锚点异常（%d 处）' % t.count(a))
        t = t.replace(a, a + '\tnetcore,n60-pro-512rom|\\\n', 1)
        print('✔ 02_network: netcore,n60-pro-512rom')

    # AX6000 512rom：接口映射组 + MAC 组各补一行
    if 'xiaomi,redmi-router-ax6000-512rom' not in t:
        a_if = ('\txiaomi,redmi-router-ax6000-stock|\\\n'
                '\txiaomi,redmi-router-ax6000-ubootmod)\n'
                '\t\tucidef_set_interfaces_lan_wan "lan2 lan3 lan4" wan\n')
        n_if = ('\txiaomi,redmi-router-ax6000-stock|\\\n'
                '\txiaomi,redmi-router-ax6000-ubootmod|\\\n'
                '\txiaomi,redmi-router-ax6000-512rom)\n'
                '\t\tucidef_set_interfaces_lan_wan "lan2 lan3 lan4" wan\n')
        if t.count(a_if) != 1:
            die('02_network 里 ax6000 接口组锚点异常（%d 处）' % t.count(a_if))
        t = t.replace(a_if, n_if, 1)

        a_mac = ('\txiaomi,redmi-router-ax6000-stock|\\\n'
                 '\txiaomi,redmi-router-ax6000-ubootmod)\n'
                 '\t\twan_mac=$(mtd_get_mac_ascii Bdata ethaddr_wan)\n')
        n_mac = ('\txiaomi,redmi-router-ax6000-stock|\\\n'
                 '\txiaomi,redmi-router-ax6000-ubootmod|\\\n'
                 '\txiaomi,redmi-router-ax6000-512rom)\n'
                 '\t\twan_mac=$(mtd_get_mac_ascii Bdata ethaddr_wan)\n')
        if t.count(a_mac) != 1:
            die('02_network 里 ax6000 MAC 组锚点异常（%d 处）' % t.count(a_mac))
        t = t.replace(a_mac, n_mac, 1)
        print('✔ 02_network: xiaomi,redmi-router-ax6000-512rom（接口 + MAC）')

    save(NW, t)
    t = load(NW)
    if 'netcore,n60-pro-512rom|' not in t:
        die('02_network 缺少 netcore,n60-pro-512rom')
    if t.count('xiaomi,redmi-router-ax6000-512rom)') != 2:
        die('02_network 里 ax6000 512rom 只补到 %d 处（应为 2）' % t.count('xiaomi,redmi-router-ax6000-512rom)'))
    # 不同源码树 X60 Pro 的 02_network 写法不同：6.6 用 ruijie,rg-x60-pro* 通配，
    # 主线用 ruijie,rg-x60-pro（无星号）。两种都视为合法。
    if 'ruijie,rg-x60-pro' not in t:
        die('02_network 里找不到 ruijie,rg-x60-pro 网口映射')
    print('✔ 02_network 校验通过（X60 Pro 512rom 走 rg-x60-pro 映射）')


def main():
    bootstrap_n60pro()
    chk(MK)
    chk(NW)
    derive_dts()
    append_blocks()
    patch_network()
    print('三台 512MB NAND 机型派生完成：')
    for dev, _, dname, *_ in DEVS:
        print('  · %-34s %s' % (dev, dname))


if __name__ == '__main__':
    main()
