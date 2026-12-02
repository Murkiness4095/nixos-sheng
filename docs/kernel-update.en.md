# Update NixOS with a CI-built kernel closure

English · [简体中文](kernel-update.md)

This guide is for an installed `nixos-sheng` tablet with a personal flake. Native ARM64 CI compiles the kernel. Import the matching kernel, modules, and development outputs on the tablet, then let NixOS build your own initrd and system generation. This works with the existing boot configuration in either layout.

The same kernel version can require a new closure. Changes to nixpkgs, the toolchain, kernel configuration, or patches can change the Nix store paths. Reuse requires an exact match for every kernel output.

## Recommended setup: Cachix

Add these settings to the tablet's personal NixOS host module. Activate the configuration once with your current lock file so the Nix daemon picks up the cache URL and public key.

```nix
nix.settings = {
  extra-substituters = [ "https://nixos-sheng.cachix.org" ];
  extra-trusted-public-keys = [
    "nixos-sheng.cachix.org-1:sZk2C+LKVnPSRyGGprFft8ZFXUF07Hr/XiQFOyOp+yY="
  ];
};
```

The [build workflow](https://github.com/Murkiness4095/nixos-sheng/actions/workflows/build.yml) on `main` publishes the kernel, modules, and development outputs to the public [nixos-sheng cache](https://app.cachix.org/cache/nixos-sheng). The cache serves single-system and dual-boot installations using extlinux or EFI when their kernel output paths match.

For later updates, update your lock file in step 1, confirm **Publish kernel outputs to Cachix** succeeded for the corresponding build, then preview and rebuild in step 4. Nix downloads matching outputs automatically. If the preview still plans to compile the sheng kernel, check the publishing status and your configuration. Steps 2 and 3 describe the matching artifact fallback.

KDE Plasma and GNOME images include LibreOffice. Personal configurations can add `pkgs.libreoffice` to `environment.systemPackages` and use the same cache. Rebuild after **Publish LibreOffice to Cachix** succeeds for the corresponding build. The personal configuration must resolve to the same ARM64 package path, typically by using the same nixpkgs lock and package settings.

## 1. Update the personal lock file on the tablet

From your personal configuration repository, record the current working generation and check for local edits. Set `host` to the name under `nixosConfigurations` in your flake.

```bash
cd ~/Documents/nixconf
host=sheng
git status --short
readlink -f /run/booted-system
nix flake update nixos-sheng
git diff -- flake.lock
```

If your host inherits nixpkgs from `nixos-sheng`, updating that input picks up the port's pinned nixpkgs and device kernel. If you set `inputs.nixos-sheng.inputs.nixpkgs.follows = "nixpkgs"`, the tablet uses your flake's top-level nixpkgs. You can update it separately, but CI output reuse depends on matching store paths. The same applies to custom kernel overrides and patches.

## 2. Download the closure from successful ARM64 CI

Find the commit pinned for `nixos-sheng` in your `flake.lock`, then find a successful GitHub Actions run for it. Use [build](https://github.com/Murkiness4095/nixos-sheng/actions/workflows/build.yml) for a single-system installation or [build-dual](https://github.com/Murkiness4095/nixos-sheng/actions/workflows/build-dual.yml) for dual boot. Download and extract `sheng-kernel-closure` from **Artifacts** at the bottom of the run page. It should contain `kernel-outputs.txt`, `SHA256SUMS`, `revision.txt`, `flake.lock`, and `sheng-kernel-closure.nar.zst`.

To use the authenticated GitHub CLI and `jq` instead, select the workflow for your layout.

```bash
workflow=build-dual.yml  # Use build.yml for a single-system installation.
rev=$(jq -er '.nodes as $n | $n[$n[$n.root].inputs["nixos-sheng"]].locked.rev' flake.lock)
gh run list --repo Murkiness4095/nixos-sheng --workflow "$workflow" \
  --commit "$rev" --status success --limit 5
```

Choose a run with the complete closure. Replace `RUN_ID` with its numeric ID. You can also download on a computer and copy the extracted directory to the tablet before importing.

```bash
run_id=RUN_ID
artifact=$(mktemp -d)
gh run download "$run_id" --repo Murkiness4095/nixos-sheng \
  --name sheng-kernel-closure --dir "$artifact"
```

If you downloaded through the browser or copied the directory to the tablet, set `artifact` to the absolute path of the extracted directory on the tablet. If the corresponding run has expired, try a complete artifact from another successful run and still compare its paths below. If no artifact matches, build the matching configuration in native ARM64 CI or on a remote ARM builder. A rebuild on the tablet may otherwise compile the kernel.

## 3. Verify and import into the tablet's Nix store

Return to your personal flake directory from step 1 and run this in Bash. The import happens after the checksum and path comparisons pass.

```bash
(
  set -euo pipefail
  : "${artifact:?Set the tablet artifact directory}" "${host:?Set the flake hostname}"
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

Stop if checksums fail or paths differ and find a matching complete closure. Older `sheng-kernel-closure` artifacts may contain only the main kernel output, with no modules or `kernel-outputs.txt`. The `sheng-system-closure` artifact contains the entire CI system. Your personal update only needs the kernel closure.

## 4. Build, reboot, and verify

After import, inspect the build plan. If it still lists `linux-…-sheng.drv` for building, recheck the lock file and imported paths. The initrd, system generation, and other uncached packages may still build on the tablet.

```bash
nix build --dry-run ".#nixosConfigurations.$host.config.system.build.toplevel"
sudo nixos-rebuild boot --flake ".#$host" && sudo reboot
```

If your personal configuration provides `just boot` or `just os`, you can keep using it. `just boot` stages the generation for the next boot. `just os` also activates the userspace configuration. The new kernel takes effect after reboot.

After reboot, run `nixos-version`, `uname -r`, and `readlink -f /run/booted-system` to confirm the expected generation. To roll back, select the previous known-good generation in your boot menu, or run `sudo nixos-rebuild boot --rollback` and reboot.

Cachix downloads and manual imports both place outputs in your local store. Subsequent rebuilds with the same output paths reuse them as long as they remain valid.
