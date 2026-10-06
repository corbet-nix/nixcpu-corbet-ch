# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/required-fields.nix
#
# Property 1 (verbatim from checks/default.nix): `arch`, `cores`, and `threads`
# have no default; enabling nixcpu without all three stated is a hard build
# failure, never a silent guess -- proven for EACH field independently, and
# proven that a disabled declaration never forces any of them.
{
  nixosBuildFails,
  symmetricBase,
  hybridBase,
  aarch64Base,
  check,
}:
[
  # --- 1. arch/cores/threads have no default; each is independently required -----------------
  (check "arch/unset-fails-the-build" (nixosBuildFails {
    nixcpu.enable = true;
    nixcpu.cores = 4;
    nixcpu.threads = 4;
  }) "expected an enabled declaration with no arch to fail the build, but it succeeded")

  (check "cores/unset-fails-the-build" (nixosBuildFails {
    nixcpu.enable = true;
    nixcpu.arch = "x86_64";
    nixcpu.threads = 4;
  }) "expected an enabled declaration with no cores to fail the build, but it succeeded")

  (check "threads/unset-fails-the-build" (nixosBuildFails {
    nixcpu.enable = true;
    nixcpu.arch = "x86_64";
    nixcpu.cores = 4;
  }) "expected an enabled declaration with no threads to fail the build, but it succeeded")

  (check "disabled/nothing-required-even-when-entirely-unset"
    (!(nixosBuildFails { nixcpu.enable = false; }))
    "a disabled module should never force arch/cores/threads to be set -- every assertion is gated on enable"
  )

  (check "valid/symmetric-declaration-builds-fine" (
    !(nixosBuildFails symmetricBase)
  ) "a complete, internally-consistent symmetric declaration should never fail the build")

  (check "valid/hybrid-declaration-builds-fine" (
    !(nixosBuildFails hybridBase)
  ) "a complete, internally-consistent hybrid (coreTypes) declaration should never fail the build")

  (check "valid/aarch64-with-no-microarch-builds-fine" (
    !(nixosBuildFails aarch64Base)
  ) "an aarch64 host declaring no microarch at all should never fail the build")
]
