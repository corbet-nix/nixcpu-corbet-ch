# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/examples.nix
#
# Shipped examples (verbatim from checks/default.nix): three complete,
# self-contained stub hosts, each evaluated on its own.
{
  evaluates,
  exampleSymmetric,
  exampleHybrid,
  exampleAarch64,
  check,
}:
[
  (check "example/symmetric-host-evaluates" (evaluates exampleSymmetric)
    "examples/host failed to evaluate -- it is meant to be internally consistent by construction"
  )

  (check "example/hybrid-laptop-evaluates" (evaluates exampleHybrid)
    "examples/hybrid-laptop failed to evaluate -- it is meant to be internally consistent by construction"
  )

  (check "example/aarch64-host-evaluates" (evaluates exampleAarch64)
    "examples/aarch64-host failed to evaluate -- it is meant to be internally consistent by construction"
  )
]
