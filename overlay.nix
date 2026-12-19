# Sheng kernel and vendor userspace, injected into pkgs so modules can use
# pkgs.shengKernel / pkgs.shengPackages.* instead of importing paths.
final: prev: {
  shengKernel = final.callPackage ./packages/kernel { };
  shengPackages = final.callPackage ./packages/firmware { };

  # qcom-cpufreq-hw has no energy performance preference, so the stock
  # placeholder driver only offers two profiles. This adds a CPU driver that
  # maps the three profiles to the scaling governors.
  power-profiles-daemon = prev.power-profiles-daemon.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./packages/power-profiles-daemon/0001-cpu-add-a-qcom-cpufreq-hw-driver.patch
    ];
  });

  # Enabling a charge limit from UPower writes the start threshold first.
  # When it is above the current end threshold the daemon rejects its own
  # request, so write the end threshold first in that case.
  upower = prev.upower.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [
      ./packages/upower/0001-battery-raise-the-end-threshold-before-a-higher-start-threshold.patch
    ];
  });
}
