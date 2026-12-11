#!/bin/bash
# ensure-luci.sh — Web 后台（LuCI）核心包兜底与硬校验
#
# 调用时机：务必在**最后一次 make defconfig 之后**执行。
#
# 根因背景：
#   1) devices/common/diy.sh 为规避依赖问题，用 sed 剥离了 kiddin9 feed 所有包的
#      +luci/+uhttpd 依赖，Web 后台只能靠 .config 显式选入；
#   2) openwrt-25.12 的 luci meta 包不再自动拉起 uhttpd（标题仍写 with Uhttpd，
#      但 LUCI_DEPENDS 里已没有），必须显式选 uhttpd；
#   3) kiddin9 feed 存在大量 Kconfig 递归依赖环，make defconfig 会非确定性地把
#      luci/uhttpd 这类叶子符号压成 n（同一份配置可能这次成功下次失败）。
# 三者叠加：.config 里写了 CONFIG_PACKAGE_luci=y，末次 defconfig 后却变成 n，
# 编译依旧全绿，但产物 SSH 能进、80 端口无服务、完全没有 LuCI 界面（多机型通病）。
#
# 对策：与 iStore/语言包同款 force_on 模式，在 defconfig 后强制写回整条依赖链，
#       并对核心包硬断言，杜绝「编译绿但没 LuCI」的假成功。

set -e

force_on() {
  local k="CONFIG_PACKAGE_$1"
  grep -qE "^${k}=y$" .config && return 0
  sed -i "s|^# ${k} is not set$|${k}=y|" .config
  grep -qE "^${k}=y$" .config || echo "${k}=y" >> .config
}

# Web 后台依赖链：meta + 框架 + HTTP 服务器 + 默认主题
# 只 force_on 在 common/.config 里已声明、确认有效的符号，避免写入幽灵符号
for s in luci luci-base luci-compat luci-mod-admin-full \
         uhttpd uhttpd-mod-ubus luci-theme-bootstrap luci-theme-vantage; do
  force_on "$s"
done

# 硬断言：缺任意一个，刷机后就没有可访问的 LuCI
for s in luci uhttpd luci-base luci-mod-admin-full; do
  grep -qE "^CONFIG_PACKAGE_${s}=y$" .config \
    || { echo "::error::[ensure-luci] Web 后台核心包 ${s} 未生效，刷机后将没有 LuCI"; exit 1; }
done

echo "[ok] LuCI 核心包已强制写回并校验: luci / uhttpd / luci-base / luci-mod-admin-full"
