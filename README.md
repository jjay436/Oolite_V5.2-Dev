大R杂货 迷你OpenWrt 4G 随身WiFi
MagicBox AC750 双频路由 QCA9531+9887
配置：16M 闪存 / 128M 内存

## Tips
* 默认管理页面: 10.168.1.1
* 默认密码: password
* 默认SSID：OpenWrt
* LTE/4G 接口需要手动设置
* 如有任何疑问 请联系 QQ:908087650

## 编译现状（2026-12 修订）

设备在 LEDE 里的目标名是 `ar71xx/generic` 的 `oolite-v5.2-dev`，而 **ar71xx 平台在
2021-06-14 的提交 `7a50383` 里被上游整体删除**（换成了 ath79）。所以：

* 源码钉在删除前的最后一个提交 `7883a5d2e672c63c9e992a09e523892f0ed748cf`（2021-06-11，kernel 4.14），
  改动见工作流里的 `REPO_COMMIT`。
* 想追新内核（OpenWrt 24.10 / kernel 6.6）就不能再用这份 `lean.config`，得先把这块板子迁到
  `ath79`：写 DTS（QCA9531、16M NOR 分区、QCA9887 PCIe、LED/按键、4G 模块电源脚），
  可参考同为 QCA9531 + QCA9887、16M/128M 的 GL.iNet GL-AR750。迁移前务必用 TTL 备份
  原厂固件和 ART 分区。
* 16M 闪存很紧，`bin/targets/*/*/` 里的 sysupgrade 镜像超过 16384 KB 就刷不进去，
  工作流会打印警告。

## 跑一次

网页 Actions → `Build OpenWrt (Oolite V5.2)` → Run workflow（可填 `repo_commit` 覆盖源码版本），
或者推一个 tag / 等每周日的定时任务。产物在 Release 里，附带 `sha256sums.txt`。

## 本次修掉的坑

1. `runs-on: ubuntu-18.04` 已被 GitHub 下线 → 改用 `ubuntu-22.04` 跑作业，但编译实际发生在
   **`ubuntu:20.04` 容器**里：2021 年的 lede 与 glibc 2.34 不兼容，host 工具 m4 1.4.18 的
   `c-stack.c` 里 `SIGSTKSZ < 16384` 在 22.04 上直接编译失败，放回 glibc 2.31 就没事。
   依赖也不再依赖 `git.io/depends-ubuntu-1804`（该短链已停止服务），改成显式 apt 安装。
2. `actions/upload-artifact@v2` 已停止服务 → v4；顺手修掉 `path: cd openwrt/bin` 这条写错的路径。
3. `::set-output` 全部弃用 → 改用 `$GITHUB_OUTPUT` / `$GITHUB_ENV`；`steps.compile.outputs.status`
   原来从未被赋值，导致上传步骤的判断永远不成立。
4. Release 上传 `softprops/action-gh-release@v1` → v2，并补 `permissions: contents: write`。
5. 依赖 `git.io/file-transfer` 的 WeTransfer / CowTransfer 上传步骤已失效，删除。
6. `geekyeggo/delete-artifact@v1` 的 artifact 名字对不上（`bin-archive`），且该 action 已废弃，删除。
7. 定时任务从「每天」改成「每周日」，源码本来就是钉死的，每天重编没有意义。
8. `scripts/lean.sh`：`mkdir package/community` 会因目录已存在而报错；passwall 在配置里没有任何包启用，
   去掉克隆；helloworld 与 argon 增加重复判断和失败提示。
9. **feeds 索引过期**（2026-12-05）：`feeds update -a` 先按 master 头（2026 年）建索引，随后 pin 回
   2021-06 的四个 feed 提交，但索引没有重建。`libcap`、`shadowsocks-libev-*`、`luci-app-opkg` 这些
   2024 年前后已被上游删除的包不在过期索引里，安装时只打一行 `No feed for package 'libcap' found`，
   到 rootfs 阶段才炸成 `Cannot satisfy dependencies`（`default-settings` / `luci-app-ssr-plus` /
   `libwebsockets-full`）。修法：pin 之后跑 `./scripts/feeds update -i` 再 `install -a`。
   判断依据：日志里装了 `luci-app-package-manager`（2024 年才有的包），说明索引来自 master 头。

## 最近一次构建

`2026.12.05-2328-Lean`（提交 `93ab77d`，源码 `7883a5d`）：sysupgrade 13,041,668 B ≈ 12.4 MB，
212 个包，`sha256sums.txt` 里 sysupgrade 的哈希是 `9d44d12bf595872b4835260db43a356d3236c6580eedd4fb8f247d06b1cc2bfc`。
