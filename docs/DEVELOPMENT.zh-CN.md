# 开发与排障

[English](./DEVELOPMENT.md) · 简体中文

本文为中文导读。完整命令和证据见[英文原文](./DEVELOPMENT.md)。

优先通过 SSH 或 Linux USB gadget 串口获取设备状态。启动问题先检查 `/chosen`、U-Boot 黑盒和启动耗时，再决定是否构建调试镜像。Linux USB 串口在内核启动后才出现。黑屏时应同时检查系统是否上线。双系统设备请使用双系统指南中的维护路径。

## 向 main 交付

获授权合并的改动，用 `gh pr create --base main --fill --label automerge`
同时发布分支并创建 PR；仅推送或仅供审查时不加标签。人工 PR 和依赖更新使用同一个标签。
GitHub 等单系统 ARM64、双系统 ARM64 和 EFI 安装包检查通过后，执行 squash 合并并删除远端分支。

CI 失败本身就会挡住合并，不要因此关闭自动合并；临时性失败重跑，有缺陷就在原 PR 修。
要主动暂停，移除 `automerge` 或将 PR 转成草稿，再确认自动合并已关闭。
恢复时重新加标签或将 PR 标为可审查。

确认 GitHub 显示 `MERGED` 后，再 fetch/prune 并快进本地 `main`。本地分支不会由 GitHub 删除；
只清理已确认 squash 合并且没有未发布提交的对应分支，不因远端跟踪分支消失就批量删除。

[维护交接](HANDOVER.md) · [双系统指南](dual-boot.md)
