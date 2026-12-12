#!/bin/bash
#=================================================
# Kwrt openwrt-25.12：iStore 软件中心 + 简体中文一次性修复
#
# 由 devices/common/diy.sh 在 feeds 安装、quickstart 注入之后调用。
# 背景（两个静默失败，产物里看不出来）：
#  1) kiddin9 feed 的 luci-app-store 带 @(x86_64||aarch64) 架构约束，
#     defconfig 会把它静默丢弃，固件没有软件中心。与 s9xxx 仓库同一坑。
#     处理办法：树内 vendor 同名包，删掉 feed 里的副本，并去掉架构约束。
#  2) kiddin9 的 luci-base 覆盖了官方 luci-base，没有 Package/luci-base/config
#     段，LUCI_LANG_zh_Hans 符号根本不存在，CONFIG_LUCI_LANG_zh_Hans=y 被
#     defconfig 静默丢弃，所有界面保持英文。
#     处理办法：给 feeds/luci/luci.mk 打补丁，把 po/zh_Hans、po/zh-cn 词条
#     直接内嵌进每个 LuCI 包本体，并禁止生成独立 luci-i18n-* 包（避免
#     opkg/apk 文件冲突）。默认语言由 zzz-zh-cn uci-defaults 固定。
#=================================================
set -e
TOP="$(pwd)"
cd "$TOP"

echo "== I18N 1/5: luci.mk 内嵌 zh-cn 词条、禁用独立语言包 =="
python3 - <<'PYEOF'
import io
p = 'feeds/luci/luci.mk'
s = io.open(p, encoding='utf-8').read()
marker = 'luci-i18n-$(LUCI_BASENAME)-zh-cn'
if marker in s:
    print('[ok] luci.mk 已内嵌中文词条，跳过')
else:
    anchor = ''' ifneq ($(wildcard ${CURDIR}/src),)
\t$(call Build/Install/Default)
\t$(CP) $(PKG_INSTALL_DIR)/* $(1)/
 endif
endef

ifndef Package/$(PKG_NAME)/postinst'''
    assert anchor in s, 'luci.mk install anchor missing'
    block = ''' ifneq ($(wildcard ${CURDIR}/src),)
\t$(call Build/Install/Default)
\t$(CP) $(PKG_INSTALL_DIR)/* $(1)/
 endif
 ifneq ($(wildcard ${CURDIR}/po),)
\t$(INSTALL_DIR) $(1)/etc/uci-defaults
\techo "uci set luci.languages.zh_cn='简体中文 (Simplified Chinese)'; uci commit luci" \\
\t\t> $(1)/etc/uci-defaults/luci-i18n-$(LUCI_BASENAME)-zh-cn
\t$(INSTALL_DIR) $(1)$(LUCI_LIBRARYDIR)/i18n
\t$(foreach po,$(wildcard ${CURDIR}/po/zh_Hans/*.po ${CURDIR}/po/zh-cn/*.po ${CURDIR}/src/po/zh-cn/*.po), \\
\t\tpo2lmo $(po) \\
\t\t\t$(1)$(LUCI_LIBRARYDIR)/i18n/$(basename $(notdir $(po))).zh-cn.lmo;)
 endif
endef

ifndef Package/$(PKG_NAME)/postinst'''
    s = s.replace(anchor, block, 1)
    old = '$(foreach lang,$(LUCI_LANGUAGES),$(if $(LUCI_LANG.$(lang)),$(eval $(call LuciTranslation,$(firstword $(LUCI_LC_ALIAS.$(lang)) $(lang)),$(lang)))))'
    assert old in s, 'LuciTranslation foreach anchor missing'
    s = s.replace(old, '# ' + old, 1)
    io.open(p, 'w', encoding='utf-8', newline='\n').write(s)
    print('[ok] luci.mk 中文内嵌补丁已应用')
PYEOF

echo "== I18N 2/5: vendor iStore 到 package/ 并去掉架构约束 =="
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
git clone -q --depth 1 --filter=blob:none --sparse https://github.com/kiddin9/op-packages.git "$tmp/repo"
git -C "$tmp/repo" sparse-checkout set luci-app-store taskd luci-lib-taskd luci-lib-xterm
for p in luci-app-store taskd luci-lib-taskd luci-lib-xterm; do
  # 两处同名包并存时 kconfig 仍读 feed 那份（带架构约束），必须先删 feed 副本
  rm -rf "package/feeds/kiddin9/$p" "package/feeds/luci/$p" "package/$p"
  cp -a "$tmp/repo/$p" "package/$p"
  [ -f "package/$p/Makefile" ] || { echo "::error::iStore 包缺失: $p"; exit 1; }
done
sed -i 's#@(x86_64||aarch64) ##' package/luci-app-store/Makefile
if grep -q '@(x86_64||aarch64)' package/luci-app-store/Makefile; then
  echo "::error::iStore 架构约束未去掉，defconfig 会再次静默丢弃"; exit 1
fi
echo "[ok] iStore 软件中心已 vendor 到 package/"

echo "== I18N 3/5: my-default-settings 默认语言固定 zh-cn =="
while IFS= read -r f; do
  sed -i "s/set luci.main.lang='auto'/set luci.main.lang='zh-cn'/" "$f"
done < <(find feeds package -type f -path '*/my-default-settings/files/etc/uci-defaults/*' 2>/dev/null || true)

echo "== I18N 4/5: quickstart 全量中文化（controller + view，抗上游滚动更新）=="
# 背景：quickstart 来自 kiddin9/op-packages（main 分支，随时更新）。Vue 界面语言由
#   controller/quickstart.lua 与 luasrc/view/quickstart/*.htm 里各自的 vue_lang() 决定，
#   它们都读 i18n.translate("quickstart_vue_lang")；lmo 词条缺失或上游结构变化时会回退 en，
#   于是首页 / NetworkGuide 向导 / NetworkPort(NIC Assignment) 全变英文。
# 一次性修法：不依赖 lmo、不依赖行号，遍历所有相关文件把语言来源直接写死 zh-cn，
#   并把菜单标题写死中文。幂等，可重复执行，上游改动后重跑仍生效。
QS_FILES="$(find feeds package -type f \
  \( -path '*/luci-app-quickstart/luasrc/controller/*.lua' \
     -o -path '*/luci-app-quickstart/luasrc/view/*.htm' \
     -o -path '*/luci-app-quickstart/luasrc/view/quickstart/*.htm' \
  \) 2>/dev/null || true)"
qs_count=0
for q in $QS_FILES; do
  python3 - "$q" <<'PYEOF'
import sys, io
p = sys.argv[1]
try:
    s = io.open(p, encoding="utf-8").read()
except Exception as e:
    print("::warning::读取失败 %s: %s" % (p, e)); sys.exit(0)
old = s
# 语言来源：直接返回 zh-cn（覆盖 translate 的各种写法与大小写空格差异）
import re
s = re.sub(r'i18n\.translate\(\s*["\']quickstart_vue_lang["\']\s*\)', '"zh-cn"', s)
# 菜单/标题：写死中文，绕过 lmo
s = s.replace('_("NetworkGuide")', '"网络向导"')
s = s.replace('_("NetworkPort")', '"网口配置"')
s = s.replace('_("QuickStart")', '"快速启动"')
if s != old:
    io.open(p, "w", encoding="utf-8", newline="\n").write(s)
    print("[zh] 已中文化: %s" % p)
PYEOF
  qs_count=$((qs_count+1))
done
# 硬断言：语言文件确实被写死 zh-cn（首页 home.htm + controller 至少一个命中 translate 替换或已有 zh-cn）
qhome="$(find feeds package -type f -path '*/luci-app-quickstart/luasrc/view/quickstart/home.htm' 2>/dev/null | head -n1 || true)"
qctl="$(find feeds package -type f -path '*/luci-app-quickstart/luasrc/controller/quickstart.lua' 2>/dev/null | head -n1 || true)"
if [ -z "$qctl" ]; then
  echo "::error::未找到 quickstart controller，界面中文无法保证"; exit 1
fi
python3 - "$qctl" "$qhome" <<'ASSERTEOF'
import sys, io
ctl = sys.argv[1]
home = sys.argv[2] if len(sys.argv) > 2 else ""
def check(p, label):
    if not p:
        return
    try:
        s = io.open(p, encoding="utf-8").read()
    except Exception:
        return
    if "i18n.translate" in s and "quickstart_vue_lang" in s:
        # 只要 translate(...) 还没被写死，语言就可能回退英文
        import re
        if re.search(r'i18n\.translate\(\s*["\']quickstart_vue_lang["\']\s*\)', s):
            print("::error::%s 仍存在 translate(quickstart_vue_lang)，语言会回退英文" % label)
            sys.exit(1)
check(ctl, "quickstart controller")
check(home, "quickstart home.htm")
ASSERTEOF
echo "[ok] quickstart 全量中文化完成（扫描 $qs_count 个文件；controller + view 均写死 zh-cn）"
h="$(find feeds package -type f -path '*/luci-app-quickstart/root/etc/quickstart/home-launcher.json' 2>/dev/null | head -n1 || true)"
if [ -n "$h" ]; then
  python3 - "$h" <<'PYEOF'
import json, sys
p = sys.argv[1]
try:
    with open(p, encoding='utf-8') as f:
        d = json.load(f)
except Exception as e:
    print('::warning::home-launcher.json 解析失败: %s' % e)
    sys.exit(0)
v = d.setdefault('value', {})
fav = v.setdefault('favorites', [])
links = v.setdefault('links', [])
lid = 'user-link:istore'
if lid not in fav:
    fav.insert(0, lid)
if not any(x.get('id') == lid for x in links):
    links.insert(0, {
        'id': lid,
        'name': 'iStore 软件中心',
        'url': 'http://localhost/cgi-bin/luci/admin/services/store',
        'glyph': 'store',
    })
with open(p, 'w', encoding='utf-8', newline='\n') as f:
    json.dump(d, f, ensure_ascii=False, separators=(',', ':'))
print('[ok] 首页启动器已加入 iStore 软件中心入口')
PYEOF
else
  echo "::warning::未找到 home-launcher.json，跳过 iStore 快捷入口"
fi

echo "== I18N 5/5: 默认简体中文 uci-defaults =="
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/zzz-zh-cn <<'UCIDEFAULT'
#!/bin/sh
uci -q set luci.main.lang='zh-cn'
uci -q set luci.languages.zh_cn='简体中文 (Simplified Chinese)'
uci -q commit luci
exit 0
UCIDEFAULT
chmod +x files/etc/uci-defaults/zzz-zh-cn

echo "✔ iStore + 简体中文注入完成"
