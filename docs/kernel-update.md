# 用 CI 内核闭包更新 NixOS

简体中文 · [English](kernel-update.en.md)

适用于已安装 `nixos-sheng`、通过个人 flake 更新的平板。GitHub ARM64 CI 负责编译内核。平板导入与个人配置完全匹配的内核本体、模块和开发输出，再生成自己的 initrd 和系统世代。此流程适用于单系统和双系统的现有启动配置。

内核版本号相同也可能需要新闭包。nixpkgs、工具链、内核配置或补丁变化都可能改变 Nix store 路径。是否能复用，以全部输出路径是否匹配为准。

## 推荐方式：配置 Cachix

在平板的个人 NixOS 主机模块中加入以下设置，并先用当前锁文件激活一次，让 Nix daemon 读取缓存地址和公钥。

```nix
nix.settings = {
  extra-substituters = [ "https://nixos-sheng.cachix.org" ];
  extra-trusted-public-keys = [
    "nixos-sheng.cachix.org-1:sZk2C+LKVnPSRyGGprFft8ZFXUF07Hr/XiQFOyOp+yY="
  ];
};
```

`main` 的 [build 工作流](https://github.com/Murkiness4095/nixos-sheng/actions/workflows/build.yml) 将内核、模块和开发输出发布到 [nixos-sheng 缓存](https://app.cachix.org/cache/nixos-sheng)。平板可直接读取公开缓存。此缓存适用于输出路径匹配的 extlinux 和 EFI 单、双系统配置。

之后按第 1 步更新个人锁文件，确认对应 CI 的 **Publish kernel outputs to Cachix** 成功，再按第 4 步预览并 rebuild。命中缓存时，Nix 自动下载这些输出。若预览仍计划编译 sheng 内核，先核对发布状态和配置，再用第 2～3 步手动导入匹配产物。

KDE Plasma 和 GNOME 镜像包含 LibreOffice。个人配置可将 `pkgs.libreoffice` 加入 `environment.systemPackages`，并复用上述缓存。等对应构建的 **Publish LibreOffice to Cachix** 成功后再重建。个人配置需要求值得到同一 ARM64 软件包路径，通常意味着使用相同的 nixpkgs 锁定版本和软件包设置。

## 1. 在平板更新个人锁文件

在个人配置仓库里操作。下面以 flake 主机名 `sheng` 为例，按实际配置修改。先记录当前可用世代并检查工作区改动。

```bash
cd ~/Documents/nixconf
host=sheng
git status --short
readlink -f /run/booted-system
nix flake update nixos-sheng
git diff -- flake.lock
```

如果你的配置继承移植仓库的 nixpkgs，更新 `nixos-sheng` 输入会沿用该版本锁定的 nixpkgs 和设备内核。若设置了 `inputs.nixos-sheng.inputs.nixpkgs.follows = "nixpkgs"`，平板用个人 flake 的顶层 nixpkgs。你可以单独更新它，但仓库 CI 只有在内核输出路径恰好一致时才能复用。自行覆盖内核或打补丁也一样。

## 2. 从成功的 ARM64 CI 下载闭包

先找个人 `flake.lock` 锁定的 `nixos-sheng` 提交，在 GitHub Actions 找该提交的成功构建。单系统选 [build](https://github.com/Murkiness4095/nixos-sheng/actions/workflows/build.yml)，双系统选 [build-dual](https://github.com/Murkiness4095/nixos-sheng/actions/workflows/build-dual.yml)。在该 run 页面底部的 **Artifacts** 下载并解压 `sheng-kernel-closure`。其中应有 `kernel-outputs.txt`、`SHA256SUMS`、`revision.txt`、`flake.lock` 和 `sheng-kernel-closure.nar.zst`。

也可以用已登录的 GitHub CLI 和 `jq` 查找并下载。设定与平板布局对应的 `workflow`。

```bash
workflow=build-dual.yml  # 单系统改成 build.yml
rev=$(jq -er '.nodes as $n | $n[$n[$n.root].inputs["nixos-sheng"]].locked.rev' flake.lock)
gh run list --repo Murkiness4095/nixos-sheng --workflow "$workflow" \
  --commit "$rev" --status success --limit 5
```

从上一步选择有完整闭包的 run ID，再执行以下命令。也可以在电脑下载并将整个解压目录传到平板，导入步骤在平板执行。

```bash
run_id=在此填入实际run的数字ID
artifact=$(mktemp -d)
gh run download "$run_id" --repo Murkiness4095/nixos-sheng \
  --name sheng-kernel-closure --dir "$artifact"
```

如果使用浏览器下载，或把目录从电脑传到了平板，将 `artifact` 设为平板上的解压目录绝对路径。若对应 run 已过期，可以试其他成功 run 的完整闭包，仍要做下一步的路径比对。没有匹配产物时，用匹配配置的 ARM64 CI 或远程 ARM builder 构建；此时直接 rebuild 可能在平板上编译内核。

## 3. 校验并导入平板的 Nix store

回到第 1 步的个人 flake 目录，在 Bash 中执行。校验和比对全部通过后才导入。

```bash
(
  set -euo pipefail
  : "${artifact:?请先设置平板上的闭包目录}" "${host:?请先设置 flake 主机名}"
  (cd "$artifact" && sha256sum -c SHA256SUMS)
  drv=$(nix eval --no-write-lock-file --raw \
    ".#nixosConfigurations.$host.config.boot.kernelPackages.kernel.drvPath")
  outputs=$(nix-store --query --outputs "$drv")
  diff -u <(printf '%s\n' "$outputs" | LC_ALL=C sort) \
    <(LC_ALL=C sort "$artifact/kernel-outputs.txt")
  zstd -dc "$artifact/sheng-kernel-closure.nar.zst" | sudo nix-store --import
  mapfile -t paths <<< "$outputs"
  nix-store --check-validity "${paths[@]}"
)
```

出现校验失败或路径不同就停在这里，换成匹配的完整闭包。较旧的 `sheng-kernel-closure` 可能只有内核主输出，缺模块或 `kernel-outputs.txt`，无法保证跳过编译。系统闭包 `sheng-system-closure` 是 CI 的整套系统，个人配置更新只需导入内核闭包。

## 4. 构建、重启和验证

导入验证通过后，先空跑查看计划。如果还列出 `linux-…-sheng.drv` 要构建，先核对锁文件和导入的路径。initrd、系统世代和其他未命中缓存的软件仍可能本地构建。

```bash
nix build --dry-run ".#nixosConfigurations.$host.config.system.build.toplevel"
sudo nixos-rebuild boot --flake ".#$host" && sudo reboot
```

已有 `just boot` 或 `just os` 的个人配置也可以继续使用原命令。`just boot` 写入下次启动的世代，`just os` 还会激活用户态配置。新内核在重启后才生效。

重启后运行 `nixos-version`、`uname -r` 和 `readlink -f /run/booted-system`。确认启动的是预期的新世代。需要回退时，在当前启动菜单选择原先可用的世代，或执行 `sudo nixos-rebuild boot --rollback` 后重启。

手动导入和 Cachix 下载都会把输出放入本机 store。只要这些输出仍有效，且内核的构建路径不变，后续 rebuild 会直接复用。
