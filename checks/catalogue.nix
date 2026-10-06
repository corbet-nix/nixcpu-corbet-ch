# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/catalogue.nix
#
# Property 5+6 (verbatim from checks/default.nix): `lib.catalogue.microarchLevels`
# contains exactly the four x86-64 psABI levels this repo documents, each with
# the specific feature flags its own description claims, and no `aarch64-*` key
# at all; `microarch`'s type accepts only those keys.
{
  lib,
  catalogue,
  check,
}:
[
  # --- 5. the catalogue itself: exactly four x86-64 levels, the documented feature sets --------
  (check "catalogue/exactly-four-x86_64-levels" (
    lib.sort (a: b: a < b) (lib.attrNames catalogue.microarchLevels) == [
      "x86_64-v1"
      "x86_64-v2"
      "x86_64-v3"
      "x86_64-v4"
    ]
  ) "got: ${builtins.toJSON (lib.attrNames catalogue.microarchLevels)}")

  (check "catalogue/no-aarch64-level-exists"
    (!(lib.any (n: lib.hasPrefix "aarch64" n) (lib.attrNames catalogue.microarchLevels)))
    "the catalogue must never define an aarch64-* level -- see lib/catalogue.nix's own header for why"
  )

  (check "catalogue/v3-requires-avx2-bmi2-fma" (lib.all
    (f: lib.elem f catalogue.microarchLevels."x86_64-v3".requiredFeatures)
    [
      "avx2"
      "bmi2"
      "fma"
    ]
  ) "got: ${builtins.toJSON catalogue.microarchLevels."x86_64-v3".requiredFeatures}")

  (check "catalogue/v4-requires-avx512f" (lib.elem "avx512f"
    catalogue.microarchLevels."x86_64-v4".requiredFeatures
  ) "got: ${builtins.toJSON catalogue.microarchLevels."x86_64-v4".requiredFeatures}")

  (check "catalogue/v1-requires-no-avx-of-any-kind" (
    !(lib.any (f: lib.hasInfix "avx" f) catalogue.microarchLevels."x86_64-v1".requiredFeatures)
  ) "got: ${builtins.toJSON catalogue.microarchLevels."x86_64-v1".requiredFeatures}")

  (check "catalogue/scheduler-flavours-bore-and-eevdf-share-known-features"
    (catalogue.schedulerFlavours.bore.knownFeatures == catalogue.schedulerFlavours.eevdf.knownFeatures)
    "a BORE kernel exposes the identical sched_features flag names as vanilla EEVDF -- see modules/nixcpu.nix's own `scheduler` option description"
  )
]
