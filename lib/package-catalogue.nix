# SPDX-License-Identifier: MIT OR Apache-2.0
# CPU package catalogue: a capability says WHAT a host needs, while each backend resolves the
# appropriate package or native NixOS option. This is deliberately separate from catalogue.nix's
# hardware facts so importing `nixcpu.nixosModules.nixcpu` remains pure data at zero package cost.
#
# The two name channels follow the established nixgpu/nixfs shape. `nixpkgs = null` for microcode
# is intentional: NixOS owns it through hardware.cpu.<vendor>.updateMicrocode rather than by
# putting a blob package in environment.systemPackages. Arch's mkinitcpio microcode hook consumes
# the named pacman package directly, so it is a normal Arch package entry.
{ }:
{
  microcode = {
    summary = ''
      Early CPU microcode for a bare-metal x86 boot path. It is a security/stability firmware
      update, not a performance tuning service; the kernel consumes the matching vendor blob from
      the initrd during a normal reboot.
    '';
    vendors = {
      amd.package = {
        arch = "amd-ucode";
        nixpkgs = null;
      };
      intel.package = {
        arch = "intel-ucode";
        nixpkgs = null;
      };
    };
  };

  telemetry = {
    summary = ''
      Read-only x86 frequency, residency, temperature, power, and throttling observation through
      turbostat. This installs a diagnostic; it neither changes an EPP/governor policy nor writes
      hardware state.
    '';
    neutral.packages = [
      {
        arch = "turbostat";
        nixpkgs = "linuxPackages.turbostat";
      }
    ];
  };

  msr = {
    summary = ''
      Root-level access to documented x86 model-specific registers through rdmsr and wrmsr. This
      is deliberately separate from telemetry: installing it grants a dangerous diagnostic tool,
      but no module here invokes it or loads the msr kernel module.
    '';
    neutral.packages = [
      {
        arch = "msr-tools";
        nixpkgs = "msr-tools";
      }
    ];
  };
}
