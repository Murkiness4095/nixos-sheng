# nixos-sheng

[English](./README.en.md) · 简体中文

[中文文档索引](docs/index.md)

Xiaomi Pad 6S Pro（sheng）的标准 NixOS + U-Boot 移植，提供独立的单系统与 Android/NixOS 双系统产物。
设备支持优先参考 [debian-sheng](https://github.com/ianchb/debian-sheng)，使用 Nix 包和 NixOS 模块集成。

当前内核：7.3.4（第 16 世代已验证启动），NixOS 26.11。双系统采用 Android A 槽 / `userdata`、NixOS B 槽 / `linux`。
启动、标准 rebuild、世代回退、双向切换及多项外设已实测；桌面体验、长期待机等仍需验证。
“能构建”“设备被识别”“实际交互成功”在文档中分别记录，不宣称全部功能已对齐 Debian。

| 你要做什么 | 从这里开始 |
| --- | --- |
| 下载 EFI 或 extlinux 安装包（TTY、KDE Plasma、GNOME、Denial） | [GitHub Releases](https://github.com/Murkiness4095/nixos-sheng/releases)、[EFI 安装指南](docs/efi-install.md)、[双系统指南](docs/dual-boot.md) |
| 接替维护、让其他 agent 接手 | [维护交接](docs/HANDOVER.md)、[agent 工作约定](AGENTS.md) |
| 安装单系统、了解项目实现 | [项目说明](docs/README.md) |
| 安装/维护双系统、切换 Android | [双系统指南](docs/dual-boot.md) |
| 从 extlinux 迁移到 EFI、全新 EFI 安装 | [EFI 安装与迁移](docs/efi-install.md) |
| 可选 initrd、ext4 上的 tmpfs 根目录 | [启动与持久化说明](docs/initrd-tmpfs.md)、[preservation 样板](examples/tmpfs-root.nix) |
| 查看功能实测范围、笔配对及指纹注意事项 | [外设验证](docs/peripheral-validation.md) |
| 了解本轮移植过程、失败尝试和验证证据 | [2026-11-06～07 移植记录](docs/history/2026-11-06-07.md) |
| 选择下一项工作 | [待办与验收标准](TODO.md) |
| 调试启动、读日志、检查旧脚本 | [开发指南](docs/DEVELOPMENT.md)、[历史排障笔记](docs/bringup-notes.md) |
| 核对 Debian 方案与版本选择 | [Debian 参考策略](docs/debian-reference.md) |

Actions 中 `build` 构建单系统，`build-dual` 构建双系统；修改代码推送到 `main` 会分别触发两条工作流，
Release 中 `flash-efi-*` 使用 U-Boot + systemd-boot，需要 `sheng-esp`。`flash-extlinux-*` 从根分区的 `/boot/extlinux` 启动，无需 ESP，也可通过 `build` 或 `build-dual` 手动构建。7.3.6 r1 的 `flash-*` 均为 EFI。已有 extlinux 系统可按指南原地迁移。[EFI 安装与迁移](docs/efi-install.md)
EFI 临时启动与虚拟机验证的选项见 [EFI 实验说明](docs/efi-probe.md#actions-里选哪个)。
手动运行时先选择单系统或双系统工作流，再用 `image` 选择 `tty`、`kde`、`gnome` 或 `denial`。
构建 `tty` 时可填写 `tty_username`。默认 `root`，填写其他用户名会创建普通用户并自动登录。
默认 `none` 只生成更新用闭包。普通提交和 PR 跑检查并导出闭包。
只有 `packages/kernel/source.json` 中的内核版本或源码提交变更进入 `main` 时，才自动触发 [发布](https://github.com/Murkiness4095/nixos-sheng/releases)。CI 校验完毕后直接公开正式 Release。
EFI 和 extlinux 各提供单系统 `userdata`、双系统 `linux` 的 TTY、KDE Plasma、GNOME、Denial 安装包，共 16 套。另外提供 8 套 EFI 系统闭包、共用内核闭包和校验和。Denial 镜像默认使用移动端 shell。手动构建、其他依赖更新和文档修改不发 Release。
已安装的设备可按[内核更新指南](docs/kernel-update.md)配置 Cachix，更新个人配置时自动下载匹配的预编译内核。

刷写前先确认模式：现有 `fastboot-flash`、`flash-uboot` 会写两个 boot 槽，`flash-rootfs` 会擦写
`userdata`，均不能直接用于保留 Android 的双系统安装。双系统请按独立指南操作。

## 赞助

[查看赞助方式](docs/sponsor.md)
