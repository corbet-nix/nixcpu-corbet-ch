# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/topology.nix
#
# Property 3 (verbatim from checks/default.nix): `threads < cores` is a hard
# build failure; `threads == cores` and `threads > cores` both build fine.
{
  nixosBuildFails,
  symmetricBase,
  check,
}:
[
  # --- 3. threads >= cores, both directions ---------------------------------------------------
  (check "topology/threads-below-cores-fails-the-build" (nixosBuildFails {
    nixcpu.enable = true;
    nixcpu.arch = "x86_64";
    nixcpu.cores = 8;
    nixcpu.threads = 4;
  }) "expected threads < cores to fail the build, but it succeeded")

  (check "topology/threads-equal-cores-builds-fine" (
    !(nixosBuildFails {
      nixcpu.enable = true;
      nixcpu.arch = "x86_64";
      nixcpu.cores = 8;
      nixcpu.threads = 8;
    })
  ) "threads == cores (no SMT) should never fail the build")

  (check "topology/threads-above-cores-builds-fine" (
    !(nixosBuildFails symmetricBase)
  ) "threads > cores (SMT) should never fail the build")
]
