#!/bin/bash
#=================================================
shopt -s extglob

# dwarves 1.31 官方 tar.xz（含 lib/bpf 子模块）在 fedorapeople 偶发 reset/404。
# Debian/Ubuntu 的 dwarves_1.31.orig.tar.xz 与 OpenWrt PKG_HASH 完全一致，作为镜像。
# 预下载到 dl/ 后 download.pl 校验 hash 匹配即跳过联网下载，一处修复覆盖所有 target。
if [ -f tools/dwarves/Makefile ]; then
  DW_HASH=0a7f255ccacf8cc7f8cd119099eb327179b4b3c67cb015af646af6d0cb03054d
  DW_FILE=dwarves-1.31.tar.xz
  if [ ! -f "dl/$DW_FILE" ] || [ "$(sha256sum "dl/$DW_FILE" | cut -d" " -f1)" != "$DW_HASH" ]; then
    mkdir -p dl
    ok=0
    for url in \
      http://archive.ubuntu.com/ubuntu/pool/universe/d/dwarves/dwarves_1.31.orig.tar.xz \
      https://fedorapeople.org/~acme/dwarves/dwarves-1.31.tar.xz \
      https://mirrors.edge.kernel.org/ubuntu/pool/universe/d/dwarves/dwarves_1.31.orig.tar.xz; do
      echo "[dwarves] 尝试下载 $url"
      curl -fL --retry 3 --connect-timeout 10 --max-time 300 -o "dl/$DW_FILE.tmp" "$url" && { ok=1; break; }
    done
    [ "$ok" = 1 ] || { echo "::error::dwarves 官方完整源码包下载失败"; exit 1; }
    GOT="$(sha256sum "dl/$DW_FILE.tmp" | cut -d" " -f1)"
    [ "$GOT" = "$DW_HASH" ] || { echo "::error::dwarves tarball hash 不匹配: $GOT"; exit 1; }
    mv -f "dl/$DW_FILE.tmp" "dl/$DW_FILE"
  fi
  sed -i -E 's#^PKG_SOURCE:=.*#PKG_SOURCE:=$(PKG_NAME)-$(PKG_VERSION).tar.xz#' tools/dwarves/Makefile
  sed -i -E "s#^PKG_HASH:=.*#PKG_HASH:=$DW_HASH#" tools/dwarves/Makefile
  echo "[dwarves] 已预置官方完整 tarball（含 lib/bpf 子模块）到 dl/，hash 校验通过"
fi

sed -i '$a src-git kiddin9 https://github.com/kiddin9/op-packages.git;main' feeds.conf.default
sed -i "/telephony/d" feeds.conf.default

sed -i "s?targets/%S/packages?targets/%S/\$(LINUX_VERSION)?" include/feeds.mk

sed -i '/	refresh_config();/d' scripts/feeds

sed -i "s?git.openwrt.org/\(project\|feed\)?github.com/openwrt?g" feeds.conf.default

./scripts/feeds update -a
./scripts/feeds install -a -p kiddin9 -f
./scripts/feeds install -a

# kiddin9 feed 的 dufs 包 Makefile 偶发损坏（metadata 报 ERROR: please fix feeds/kiddin9/dufs），
# 该包未被任何机型选用，直接剔除以消除随机构建失败
rm -rf feeds/kiddin9/dufs

# kiddin9 feed 的 fullconenat 在 25.12 下解析不出 PKG_SOURCE，
# make 直接报 `Makefile:69: *** ERROR: Unknown pack format for file .../tmp/dl/.`，
# 并行与单线程重跑都必失败，导致整轮 world 编译中断（Kwrt run 45556909662）。
# 处理同 dufs：连 feeds 源目录与 install 出来的软链一起删，
# 之后 defconfig 会自动丢弃 kmod-fullconenat / luci-app-fullconenat 等符号。
for bad in fullconenat; do
	rm -rf "feeds/kiddin9/$bad" "package/feeds/kiddin9/$bad"
	echo ">>> 已剔除 kiddin9/$bad（下载配方损坏，Unknown pack format）"
done

# kiddin9 的 xray-core 26.12.22 已内置 anytls / vmess-alterid / naive /
# shadowsocksr / tuic / snell / shadowtls / kcptun（见其 Makefile PKG_LICENSE），
# 110~180 这批 add-*/restore-* 补丁再打会在 infra/conf/vmess.go 等处
# "hunk FAILED"，导致 xray-core 编译中断（Kwrt run 51986041211/52270598373）。
# 删除全部过时补丁；保留 100-restore-allow-insecure 与 190/200/210 硬件加速 overlay。
rm -f feeds/kiddin9/xray-core/patches/1[1-8]0-*.patch
echo ">>> 已移除过时的 xray-core 110~180 补丁（上游 26.12.22 已内置）"

sed --follow-symlinks -i "s#%C\"#%C by Kiddin'\"#" package/base-files/files/etc/os-release
sed -i -e '$a /etc/bench.log' \
        -e '/\/etc\/profile/d' \
        -e '/\/etc\/shinit/d' \
        package/base-files/files/lib/upgrade/keep.d/base-files-essential
sed -i -e '/^\/etc\/profile/d' \
        -e '/^\/etc\/shinit/d' \
        package/base-files/Makefile
sed -i "s/192.168.1/10.0.0/" package/base-files/files/bin/config_generate

sed -i "s#false; \\\#true; \\\#" include/download.mk

wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/package/kernel/linux/modules/video.mk -P package/kernel/linux/modules/
wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/package/network/utils/nftables/patches/002-nftables-add-fullcone-expression-support.patch -P package/network/utils/nftables/patches/
wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/package/libs/libnftnl/patches/001-libnftnl-add-fullcone-expression-support.patch -P package/libs/libnftnl/patches/
wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/package/firmware/wireless-regdb/patches/600-custom-change-txpower-and-dfs.patch -P package/firmware/wireless-regdb/patches/
wget -N  https://github.com/coolsnowwolf/lede/raw/refs/heads/master/package/system/fstools/patches/0200-ntfs3-with-utf8.patch -P package/system/fstools/patches/
wget -N https://github.com/openwrt/fstools/commit/5e371ecfa7f6289db816b6ce07da5a039fb0a5c8.patch -O package/system/fstools/patches/0300-block-dont-log-error-when-fstab-missing.patch
wget -N https://github.com/immortalwrt/immortalwrt/raw/refs/heads/openwrt-25.12/config/Config-kernel.in -P config/

rm -rf package/libs/openssl package/network/services/ppp
git_clone_path openwrt-25.12 https://github.com/immortalwrt/immortalwrt package/libs/openssl package/network/services/ppp
sed -i 's/\[ "\$(uci get syncdial\.config\.enabled)" -eq "1" \]/[ "$(uci -q get syncdial.config.enabled)" = "1" ]/g' package/network/services/ppp/files/ppp.sh 2>/dev/null || true

echo "$(date +"%s")" >version.date
sed -i '/$(curdir)\/compile:/c\$(curdir)/compile: package/opkg/host/compile' package/Makefile
sed -i "s/DEFAULT_PACKAGES:=/DEFAULT_PACKAGES:=luci-app-firewall luci-app-package-manager luci-app-upnp \
luci-app-quickactions luci-base luci-compat luci-lib-ipkg luci-lib-fs luci-app-crontab-wizard \
coremark wget-ssl curl autocore htop nano zram-swap kmod-tcp-bbr bash openssh-sftp-server block-mount luci-app-log resolveip ds-lite swconfig luci-app-fan luci-app-footstrap-files /" include/target.mk

sed -i "s/^.*vermagic$/\techo '1' > \$(LINUX_DIR)\/.vermagic/" include/kernel-defaults.mk

status=$(curl -H "Authorization: token $REPO_TOKEN" -s "https://api.github.com/repos/kiddin9/op-packages/actions/runs" | jq -r '.workflow_runs[0].status')
echo "$status"
while [[ "$status" == "in_progress" || "$status" == "queued" ]];do
	echo "wait 5s"
	sleep 5
	status=$(curl -H "Authorization: token $REPO_TOKEN" -s "https://api.github.com/repos/kiddin9/op-packages/actions/runs" | jq -r '.workflow_runs[0].status')
done

wget -N https://raw.githubusercontent.com/openwrt/packages/master/lang/golang/golang/Makefile -P feeds/packages/lang/golang/golang/
wget -N https://raw.githubusercontent.com/openwrt/packages/master/lang/golang/golang-values.mk -P feeds/packages/lang/golang/

#sed -i "/call Build\/check-size,\$\$(KERNEL_SIZE)/d" include/image.mk

git_clone_path master https://github.com/coolsnowwolf/lede mv target/linux/generic/hack-6.12

wget -N https://raw.githubusercontent.com/coolsnowwolf/lede/master/target/linux/generic/pending-6.12/613-netfilter_optional_tcp_window_check.patch -P target/linux/generic/pending-6.12/

# find target/linux/x86 -name "config*" -exec bash -c 'cat kernel.conf >> "{}"' \;
sed -i 's/max_requests 3/max_requests 20/g' package/network/services/uhttpd/files/uhttpd.config
#rm -rf ./feeds/packages/lang/{golang,node}
sed -i "s/tty\(0\|1\)::askfirst/tty\1::respawn/g" target/linux/*/base-files/etc/inittab

date=`date +%m.%d.%Y`
sed -i -e "/\(# \)\?REVISION:=/c\REVISION:=$date" -e '/VERSION_CODE:=/c\VERSION_CODE:=$(REVISION)' include/version.mk

sed -i 's/option timeout 30/option timeout 180/g' package/system/rpcd/files/rpcd.config

sed -i \
	-e "s/+\(luci\|luci-ssl\|uhttpd\)\( \|$\)/\2/" \
	-e "s/+nginx\( \|$\)/+nginx-ssl\1/" \
	-e 's/+python\( \|$\)/+python3/' \
	-e 's?../../lang?$(TOPDIR)/feeds/packages/lang?' \
	package/feeds/kiddin9/*/Makefile

sed -i "s/OpenWrt/Kwrt/g" package/base-files/files/bin/config_generate package/base-files/image-config.in package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc config/Config-images.in Config.in include/u-boot.mk include/version.mk || true

sed -i -e "s/set \${s}.country='\${country || ''}'/set \${s}.country='\${country || \"CN\"}'/g" -e "s/set \${s}.disabled=.*/set \${s}.disabled='0'/" package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc

rm -rf package/feeds/packages/jool package/feeds/routing/batman-adv


# 首页：iStoreOS 风格 quickstart 仪表盘。修依赖丢弃/全新刷机不自启/pgrep 跳概览/firstchild 四个根因。
if [ -f ../scripts/enable-quickstart.sh ]; then
  bash ../scripts/enable-quickstart.sh .
elif [ -f "$GITHUB_WORKSPACE/scripts/enable-quickstart.sh" ]; then
  bash "$GITHUB_WORKSPACE/scripts/enable-quickstart.sh" .
else
  echo ">>> 未找到 enable-quickstart.sh，首页保持标准 LuCI 概览"
fi

# iStore 软件中心 + 简体中文（kiddin9 luci-base 覆盖与架构约束会静默丢包）
if [ -f devices/common/istore-zh.sh ]; then
  bash devices/common/istore-zh.sh || exit 1
else
  echo "::error::devices/common/istore-zh.sh 缺失，iStore/中文修复未应用"; exit 1
fi
