# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/core-types.nix
#
# Property 4 (verbatim from checks/default.nix): `coreTypes`, when set, must
# have its two groups' `cores` sum to the top-level `cores`, and its two
# groups' `cores * threadsPerCore` sum to the top-level `threads` -- each
# checked independently, each proven to fire on a mismatch and stay silent
# when it balances.
{
  lib,
  nixosBuildFails,
  hybridBase,
  symmetricBase,
  check,
}:
[
  # --- 4. coreTypes sum consistency, both fields, both directions -----------------------------
  (check "coreTypes/cores-sum-mismatch-fails-the-build"
    (nixosBuildFails (
      lib.recursiveUpdate hybridBase {
        nixcpu.coreTypes.performance.cores = 5; # 5 + 4 = 9 != cfg.cores (8)
      }
    ))
    "expected a coreTypes.*.cores sum that disagrees with the top-level cores to fail the build, but it succeeded"
  )

  (check "coreTypes/threads-sum-mismatch-fails-the-build"
    (nixosBuildFails (
      lib.recursiveUpdate hybridBase {
        nixcpu.coreTypes.performance.threadsPerCore = 2; # (4*2)+(4*1) = 12 != cfg.threads (8)
      }
    ))
    "expected a coreTypes.*.cores*threadsPerCore sum that disagrees with the top-level threads to fail the build, but it succeeded"
  )

  (check "coreTypes/balanced-sums-build-fine" (
    !(nixosBuildFails hybridBase)
  ) "coreTypes groups that correctly sum to both cores and threads should never fail the build")

  (check "coreTypes/absent-skips-both-sum-assertions-entirely" (
    !(nixosBuildFails symmetricBase)
  ) "a symmetric host declaring no coreTypes at all must never trip either sum assertion")
]
