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

echo "== I18N 4/5: quickstart 中文文案与 iStore 首页入口 =="
q="$(find feeds package -type f -path '*/luci-app-quickstart/luasrc/controller/quickstart.lua' 2>/dev/null | head -n1 || true)"
if [ -n "$q" ]; then
  sed -i 's/lang = "en"/lang = "zh-cn"/' "$q"
  # NetworkGuide 菜单标题依赖该包 zh-cn 词条；独立语言包禁用后须在控制器里直接写中文
  sed -i 's/_("NetworkGuide")/"网络向导"/' "$q"
  echo "[ok] quickstart Vue 语言回退与 NetworkGuide 菜单已中文化"
else
  echo "::warning::未找到 quickstart controller，跳过 Vue 语言修正"
fi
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
