# A generic, P/E-asymmetric laptop -- exercises `coreTypes`, the case a symmetric desktop/server
# part (see ../host) never needs. Shaped like a public hybrid-core SKU class
# (P-cores + E-cores, one thread per core) because that asymmetry is the POINT of the
# example -- but the counts below are chosen not to match any specific shipping part,
# and no operator's real inventory appears in this repo.
#
# Modelled on the shape of a modern hybrid Intel design (Alder Lake onward), where a performance
# core group and an efficiency core group coexist on one die and neither implements the same
# thread-per-core count a symmetric AMD SMT design would.
{ ... }:
{
  nixcpu.enable = true;
  nixcpu.arch = "x86_64";
  nixcpu.microarch = "x86_64-v3";
  nixcpu.cores = 8;
  nixcpu.threads = 8;
  nixcpu.coreTypes = {
    performance = { cores = 4; threadsPerCore = 1; };
    efficiency = { cores = 4; threadsPerCore = 1; };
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
