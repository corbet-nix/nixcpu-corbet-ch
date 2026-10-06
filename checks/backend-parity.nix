# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/backend-parity.nix
#
# Property 8 (verbatim from checks/default.nix): both facts backends (NixOS,
# system-manager) agree on a valid declaration and on each failure mode.
{
  lib,
  nixosBuildFails,
  smBuildFails,
  symmetricBase,
  hybridBase,
  aarch64Base,
  check,
}:
[
  # --- 8. facts backend parity: valid + every failure mode agree on both backends -------------
  (check "backend-parity/valid-symmetric-declaration-builds-on-both" (
    !(nixosBuildFails symmetricBase) && !(smBuildFails symmetricBase)
  ) "a valid symmetric declaration should never fail on either backend")

  (check "backend-parity/valid-hybrid-declaration-builds-on-both" (
    !(nixosBuildFails hybridBase) && !(smBuildFails hybridBase)
  ) "a valid hybrid declaration should never fail on either backend")

  (check "backend-parity/arch-microarch-mismatch-fails-on-both" (
    let
      bad = lib.recursiveUpdate aarch64Base { nixcpu.microarch = "x86_64-v3"; };
    in
    nixosBuildFails bad && smBuildFails bad
  ) "an arch/microarch mismatch should fail identically on both backends")

  (check "backend-parity/threads-below-cores-fails-on-both" (
    let
      bad = {
        nixcpu.enable = true;
        nixcpu.arch = "x86_64";
        nixcpu.cores = 8;
        nixcpu.threads = 4;
      };
    in
    nixosBuildFails bad && smBuildFails bad
  ) "threads < cores should fail identically on both backends")

  (check "backend-parity/coreTypes-sum-mismatch-fails-on-both" (
    let
      bad = lib.recursiveUpdate hybridBase { nixcpu.coreTypes.performance.cores = 5; };
    in
    nixosBuildFails bad && smBuildFails bad
  ) "a coreTypes cores-sum mismatch should fail identically on both backends")
]
