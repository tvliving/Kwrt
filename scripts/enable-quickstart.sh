#!/bin/bash
# 恢复 iStoreOS 风格 quickstart 仪表盘首页（截图那个：网络向导/设备/测速/家长控制/应用商店 + 流量图 + IP + 接口状态）。
# 根因（之前几次没生效的原因）：
#   1) quickstart 的 Makefile 依赖 +shadow-useradd，OpenWrt 25.12 只有 shadow-utils 子包，
#      整包被 kconfig 丢弃 → 二进制根本没进固件；
#   2) 自带 uci-defaults 只在 PKG_UPGRADE=1 时 enable/start，全新刷机不启动；
#   3) controller 里 `pgrep quickstart` 失败就 302 到 /admin/status，进程没起=永远跳概览；
#   4) 该 entry 无 title/order，dispatcher 的 firstchild 不会选它当首页。
# 本脚本一次性修掉这 4 点；在源码根目录执行：bash scripts/enable-quickstart.sh [源码根目录]
set -e
root="${1:-.}"
cd "$root"

echo "== QS 1/6 vendor luci-app-quickstart + quickstart（含 files/ 子目录）=="
if [ ! -f package/quickstart/Makefile ] || [ ! -f package/luci-app-quickstart/Makefile ]; then
  tmp="$(mktemp -d)"
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/kiddin9/op-packages.git "$tmp/repo"
  git -C "$tmp/repo" sparse-checkout set luci-app-quickstart quickstart
  for p in luci-app-quickstart quickstart; do
    rm -rf "package/feeds/istore/$p" "package/feeds/luci/$p" "package/feeds/kiddin9/$p" "package/$p"
    cp -a "$tmp/repo/$p" "package/$p"
  done
  rm -rf "$tmp"
fi
for f in package/quickstart/files/quickstart.init package/quickstart/files/quickstart.uci-default; do
  [ -f "$f" ] || { echo "::error::quickstart vendor 不完整，缺 $f"; exit 1; }
done

echo "== QS 2/6 修 Makefile：去 shadow-useradd + 修 APK 版本号（25.12 无此包/APK 不接受双 -r）=="
MK=package/quickstart/Makefile
sed -i 's/+shadow-useradd //' "$MK"
# luci-app-quickstart 上游 PKG_VERSION=0.18.0-r1 + PKG_RELEASE=53 会拼出 0.18.0-r1-r53，
# apk mkpkg 认为双 -r 版本号非法（ERROR: info field 'version' has invalid value），
# IPK 下合法但本仓库 feeds 走 apk 打包。去掉 PKG_VERSION 里的 -r1 后缀即可。
LMK=package/luci-app-quickstart/Makefile
if [ -f "$LMK" ]; then
  sed -i 's/^\(PKG_VERSION:=\).*-r1$/\10.18.0/' "$LMK"
  grep -qE '^PKG_VERSION:=0\.18\.0$' "$LMK" \
    || { echo "::error::luci-app-quickstart PKG_VERSION 修复失败，apk 会因版本号非法拒装"; exit 1; }
  echo "[ok] luci-app-quickstart 版本号 0.18.0-r1 -> 0.18.0（APK 合法）"
fi

echo "== QS 3/6 修 controller：补 title/order，去掉 pgrep 失败跳概览 =="
CTRL=package/luci-app-quickstart/luasrc/controller/quickstart.lua
python3 - "$CTRL" <<'PYEOF'
import io,re,sys
p=sys.argv[1]
s=io.open(p,encoding='utf-8').read()
s=s.replace('if luci.sys.call("pgrep quickstart >/dev/null") == 0 then','if true then',1)
new='entry({"admin", "quickstart"}, template("quickstart/home"), _("首页"), 1).leaf = true'
# 上游标题会变（无 title -> Home -> QuickStart），不能再用整串精确匹配，
# 按结构匹配整条 entry，任意标题文案都能改写成「首页」并带上 order=1
s,n=re.subn(r'entry\(\{"admin", "quickstart"\}, template\("quickstart/home"\)[^\n]*?\)\.leaf = true', new, s)
s=s.replace('luci.http.redirect(luci.dispatcher.build_url("admin", "status"))',
            'luci.template.render("quickstart/home")',1)
io.open(p,'w',encoding='utf-8',newline='\n').write(s)
print('[ok] controller 首页 entry 已改（匹配 %d 处）' % n)
PYEOF
grep -q 'template("quickstart/home"), _("首页"), 1' "$CTRL" \
  || { echo "::error::controller 首页 entry 未生效"; exit 1; }

echo "== QS 4/6 全新刷机自启 quickstart =="
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/08-quickstart-enable <<'EOF'
#!/bin/sh
# 全新刷机也 enable/start quickstart；自带 uci-defaults 只在升级时启动，这里兜底
[ -x /etc/init.d/quickstart ] && { /etc/init.d/quickstart enable; /etc/init.d/quickstart start >/dev/null 2>&1; }
[ -x /etc/init.d/startdhns ] && { /etc/init.d/startdhns enable; }
exit 0
EOF
chmod 755 files/etc/uci-defaults/08-quickstart-enable

echo "== QS 5/6 首页中文菜单名 =="
mkdir -p package/luci-app-quickstart/po/zh_Hans
printf 'msgid "首页"\nmsgstr "首页"\n' > package/luci-app-quickstart/po/zh_Hans/quickstart.po

echo "== QS 6/6 移除强制概览覆盖 =="
rm -f files/usr/share/luci/menu.d/zzz-kwrt-homepage.json

echo "== QS 7/7 .config 选包（若已存在）=="
if [ -f .config ]; then
  for sym in quickstart luci-app-quickstart luci-compat luci-lua-runtime luci-app-ttyd; do
    grep -q "^CONFIG_PACKAGE_${sym}=y$" .config || echo "CONFIG_PACKAGE_${sym}=y" >> .config
  done
  echo "[ok] quickstart 选包已写入 .config"
else
  echo "[info] .config 尚不存在，由各 workflow 在 defconfig 前自行选包"
fi

echo "✔ quickstart 首页已启用"
