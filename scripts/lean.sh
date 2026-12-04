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

# ---------------------------------------------------------------- 默认网段
if [ -f package/base-files/files/bin/config_generate ]; then
    sed -i 's/192\.168/10.168/g' package/base-files/files/bin/config_generate
    log "默认管理网段改成 10.168.x.x"
fi

log "完成"
