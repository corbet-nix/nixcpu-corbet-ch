# SPDX-License-Identifier: MIT OR Apache-2.0
# A generic aarch64 host -- proves the ONE thing a non-x86_64 machine must never carry: a
# `microarch` value. No operator's real inventory appears here; the numbers are illustrative, modelled loosely
# on the shape of an Apple Silicon Mac (nix-darwin) or an ARM VPS, neither of which this catalogue's
# `microarchLevels` has any entry for -- see lib/catalogue.nix's own header for why.
{ ... }:
{
  nixcpu.enable = true;
  nixcpu.arch = "aarch64";
  # nixcpu.microarch left unset (null default) -- deliberately: the arch/microarch assertion in
  # modules/nixcpu.nix would fail this build outright if it named any of the catalogue's x86_64-vN
  # levels. This is exactly the case that assertion exists for.
  nixcpu.cores = 8;
  nixcpu.threads = 8;

  fileSystems."/" = {
    device = "nodev";
    fsType = "tmpfs";
  };

  boot.loader.grub = {
    enable = true;
    devices = [ "nodev" ];
  };

  networking.hostName = "example-aarch64-host";
  system.stateVersion = "25.05";
}
