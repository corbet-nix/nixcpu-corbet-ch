# SPDX-License-Identifier: MIT OR Apache-2.0
# A generic, symmetric-topology host -- used by the `example/modules-evaluate` check.
#
# Not a real operator's inventory -- see the repo README for why a public schema ships an invented
# example instead. A conventional single-socket x86_64 desktop/server part: every core identical,
# uniform 2-way SMT, so there is nothing for `coreTypes` to say and it is left at its `null`
# default.
{ ... }:
{
  nixcpu.enable = true;
  nixcpu.arch = "x86_64";
  nixcpu.microarch = "x86_64-v3";
  nixcpu.cores = 12;
  nixcpu.threads = 24;
  # scheduler is optional and deliberately left unset here -- naming a
  # particular kernel scheduler flavour in the flagship example would read as a
  # recommendation, and this repo declares CPU facts, it does not tune anything.

  # ── Stubs NixOS demands of any bootable system ───────────────────────────
  # tmpfs on / could never boot a real machine, which is the point: this exists to type-check the
  # module, not to describe hardware.
  fileSystems."/" = {
    device = "nodev";
    fsType = "tmpfs";
  };

  boot.loader.grub = {
    enable = true;
    devices = [ "nodev" ];
  };

  networking.hostName = "example-symmetric-host";
  system.stateVersion = "25.05";
}
