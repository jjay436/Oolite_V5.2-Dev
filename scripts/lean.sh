#!/bin/bash
# 在源码树根目录执行（工作流里已 cd openwrt）。
# 只做三件事：补 ssr-plus 来源、换 argon 主题、改默认网段。
# 原来的脚本还会克隆 openwrt-passwall，但 router/lean.config 里没有任何 passwall 包，
# 克隆回来只会占时间、还容易和旧内核打架，所以去掉。

set -u

log() { echo "[diy] $*"; }

# ---------------------------------------------------------------- ssr-plus
# 钉住的 7883a5d2 里 feeds.conf.default 的 helloworld 是注释掉的，
# 所以这里直接克隆到 package/lean（不要再去 feeds.conf.default 里重复开一条，
# 否则同名包会出现两份）。
if [ -d package/lean/helloworld/.git ]; then
    log "helloworld 已存在，跳过"
else
    log "克隆 helloworld（提供 luci-app-ssr-plus，钉在 2021-06 提交）"
    rm -rf package/lean/helloworld
    mkdir -p package/lean/helloworld
    git -C package/lean/helloworld init -q
    git -C package/lean/helloworld remote add origin https://github.com/fw876/helloworld
    if git -C package/lean/helloworld fetch -q --depth 1 origin "${HELLOWORLD_COMMIT:-9ddd3d09dd042abb032e5b864689390a67f8a99b}"; then
        git -C package/lean/helloworld checkout -q FETCH_HEAD
        log "helloworld -> $(git -C package/lean/helloworld rev-parse --short HEAD)"
    else
        log "警告：helloworld 拉取失败，ssr-plus 会被 defconfig 丢掉"
    fi
fi

# ---------------------------------------------------------------- argon 主题
# luci feed 自带的是旧版 argon；这里换成 jerrykuku 的 18.06 分支，与 4.14 内核同代。
# 克隆前先清掉同名目录，避免重复包。
rm -rf package/lean/luci-theme-argon
log "克隆 luci-theme-argon（18.06）"
git clone --depth=1 -b 18.06 https://github.com/jerrykuku/luci-theme-argon.git \
    package/lean/luci-theme-argon || log "警告：argon 克隆失败，将回退到 feed 里的主题"

# ---------------------------------------------------------------- 主机检查补丁
# 钉住的那版 include/prereq-build.mk 只认 gcc 4.8~10、Python 3.5~3.9，
# Ubuntu 22.04 自带的 gcc 11 / Python 3.10 会被判成"没装"而直接失败。
# 这里只把版本正则放宽，检查本身照跑。
if [ -f include/prereq-build.mk ]; then
    python3 - <<'PY'
p = 'include/prereq-build.mk'
s = open(p).read()
before = s
s = s.replace(r'(4\.[8-9]|[5-9]\.?|10\.?)', r'(4\.[8-9]|[5-9]|1[0-9])')
s = s.replace(r'Python 3\.[5-9]\.?', r'Python 3\.(1[0-9]|[5-9])')
open(p, 'w').write(s)
print('[diy] prereq 版本检查已放宽' if s != before else '[diy] prereq 未匹配到旧正则，跳过')
PY
fi

# ---------------------------------------------------------------- 死链补丁
# 钉住的那版 linux-firmware 里，QCA99X0 的 board-2.bin 要额外从
# source.codeaurora.org 下载，而该站在 2021 年就下线了，所有镜像也都没有这个
# 具体修订（ddcec9ef…），于是整个 linux-firmware 包连 QCA9887 的固件一起编不出来。
# 本机是 QCA9887（用 tarball 里的 board.bin），根本不需要 QCA99X0 的 board-2.bin，
# 所以只摘掉这条下载，包定义保留（避免别的包按名字依赖时报缺失）。
if [ -f package/firmware/linux-firmware/qca_ath10k.mk ]; then
    python3 - <<'PY'
import re
p = 'package/firmware/linux-firmware/qca_ath10k.mk'
s = open(p, encoding='utf-8').read()
orig = s
# 1) 去掉下载定义
s = re.sub(r'QCA99X0_BOARD_REV:=.*?\$\(eval \$\(call Download,qca99x0-board\)\)\n', '', s, flags=re.S)
# 2) 去掉 ath10k-board-qca99x0 安装里对它的引用（保留 tarball 自带的 board.bin）
s = re.sub(r'\t\$\(INSTALL_DATA\) \\\n\t\t\$\(DL_DIR\)/\$\(QCA99X0_BOARD_FILE\) \\\n\t\t\$\(1\)/lib/firmware/ath10k/QCA99X0/hw2\.0/board-2\.bin\n', '', s)
open(p, 'w', encoding='utf-8').write(s)
print('[diy] qca_ath10k.mk 已摘掉 codeaurora 死链' if s != orig else '[diy] qca_ath10k.mk 未匹配到死链，跳过')
PY
fi

# ---------------------------------------------------------------- luci 头文件兜底
# 2021-06 的 luci（rpcd-mod-luci）已经在用 802.11ax / HE 的常量，但钉住的
# lede 里 libiwinfo 还是 2020-06 的版本，头文件里没有这两个枚举，编译直接报
# 'IWINFO_80211_AX' undeclared。本机是 QCA9887（11ac），补成 0 只是不显示 ax/he 字样，
# 比把 iwinfo 换成新版本风险小得多。
for c in package/feeds/luci/rpcd-mod-luci*/src/luci.c package/feeds/luci/*rpcd-mod-luci*/src/luci.c; do
    [ -f "$c" ] || continue
    python3 - "$c" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
mark = '/* diy: iwinfo 2020-06 没有 802.11ax/HE 常量，补 0 兜底 */'
if mark in s:
    print('[diy] %s 已补过' % p)
    sys.exit()
block = mark + '''
#ifndef IWINFO_80211_AX
#define IWINFO_80211_AX 0
#endif
#ifndef IWINFO_HTMODE_HE20
#define IWINFO_HTMODE_HE20 0
#endif
#ifndef IWINFO_HTMODE_HE40
#define IWINFO_HTMODE_HE40 0
#endif
#ifndef IWINFO_HTMODE_HE80
#define IWINFO_HTMODE_HE80 0
#endif
#ifndef IWINFO_HTMODE_HE160
#define IWINFO_HTMODE_HE160 0
#endif

'''
open(p, 'w', encoding='utf-8').write(block + s)
print('[diy] %s 已补 ax/he 兜底宏' % p)
PY
done

# ---------------------------------------------------------------- coreutils 的 libcap
# feeds/packages 里 coreutils 无条件带 --enable-libcap，但只有 coreutils-ls/dir/vdir
# 这几个子包才 DEPENDS +libcap；只选 coreutils 本体时 libcap 根本没编，
# configure 就死在 "checking for cap_get_file in -lcap... no"。
# 路由器上不需要 ls 显示文件 capability，直接不带 libcap，省空间也省依赖。
if [ -f feeds/packages/utils/coreutils/Makefile ]; then
    python3 - <<'PY'
p = 'feeds/packages/utils/coreutils/Makefile'
s = open(p, encoding='utf-8').read()
lines = s.split('\n')
kept = [l for l in lines if l.strip() != '--enable-libcap \\']
if len(kept) != len(lines):
    open(p, 'w', encoding='utf-8').write('\n'.join(kept))
    print('[diy] coreutils 已去掉 --enable-libcap')
else:
    print('[diy] coreutils 未匹配 --enable-libcap，跳过')
PY
fi

# ---------------------------------------------------------------- 默认网段
if [ -f package/base-files/files/bin/config_generate ]; then
    sed -i 's/192\.168/10.168/g' package/base-files/files/bin/config_generate
    log "默认管理网段改成 10.168.x.x"
fi

log "完成"
