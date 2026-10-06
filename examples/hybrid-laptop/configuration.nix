# SPDX-License-Identifier: MIT OR Apache-2.0
# A generic, P/E-asymmetric laptop -- exercises `coreTypes`, the case a symmetric desktop/server
# part (see ../host) never needs. Modelled loosely on a hybrid Intel design (Alder Lake onward,
# P-cores + E-cores, one thread per core); the counts don't match any specific shipping part and
# no operator's real inventory appears in this repo.
{ ... }:
{
  nixcpu.enable = true;
  nixcpu.arch = "x86_64";
  nixcpu.microarch = "x86_64-v3";
  nixcpu.cores = 8;
  nixcpu.threads = 8;
  nixcpu.coreTypes = {
    performance = {
      cores = 4;
      threadsPerCore = 1;
    };
    efficiency = {
      cores = 4;
      threadsPerCore = 1;
    };
  };
  # No `scheduler` declared -- left at its `null` default, a legitimate "not stated" rather than a
  # guess.

  fileSystems."/" = {
    device = "nodev";
    fsType = "tmpfs";
  };

  boot.loader.grub = {
    enable = true;
    devices = [ "nodev" ];
  };

  networking.hostName = "example-hybrid-laptop";
  system.stateVersion = "25.05";
}
