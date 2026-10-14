# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/microarch.nix
#
# Property 2 (verbatim from checks/default.nix): `nixcpu.microarch` naming an
# x86-64 psABI level while `nixcpu.arch != "x86_64"` is a hard build failure --
# proven BOTH directions, plus the type-level guard for unknown levels.
{
  lib,
  nixosBuildFails,
  symmetricBase,
  aarch64Base,
  check,
}:
[
  # --- 2. arch/microarch consistency, both directions ----------------------------------------
  (check "microarch/x86_64-microarch-on-aarch64-fails-the-build"
    (nixosBuildFails (lib.recursiveUpdate aarch64Base { nixcpu.microarch = "x86_64-v3"; }))
    "expected an x86_64 microarch level declared on an aarch64 host to fail the build, but it succeeded"
  )

  (check "microarch/matching-arch-and-microarch-builds-fine" (
    !(nixosBuildFails (lib.recursiveUpdate symmetricBase { nixcpu.microarch = "x86_64-v3"; }))
  ) "an x86_64 host declaring an x86_64 microarch level should never fail the build")

  (check "microarch/x86_64-host-with-no-microarch-builds-fine" (!(nixosBuildFails symmetricBase))
    "an x86_64 host declaring no microarch at all should never fail the build (microarch is optional)"
  )

  (check "microarch/unknown-level-fails-by-type-before-any-assertion-runs"
    (nixosBuildFails (lib.recursiveUpdate symmetricBase { nixcpu.microarch = "x86_64-v5"; }))
    "expected a microarch level absent from lib.catalogue.microarchLevels to fail the build (a type error, not an assertion), but it succeeded"
  )

  # --- recorded flags: optional, a list of names --------------------------------------------
  (check "features/recorded-flag-list-builds-fine" (
    !(nixosBuildFails (
      lib.recursiveUpdate symmetricBase {
        nixcpu.microarch = "x86_64-v3";
        nixcpu.features = [
          "avx2"
          "fma"
        ];
      }
    ))
  ) "a recorded list of /proc/cpuinfo flags should never fail the build")

  (check "features/a-bare-string-fails-by-type" (nixosBuildFails
    (lib.recursiveUpdate symmetricBase { nixcpu.features = "avx2 fma"; })
  ) "expected a space-separated string instead of a list to fail the build by type, but it succeeded")
]
