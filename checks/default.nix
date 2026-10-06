# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/default.nix
#
# EVAL-TIME tests, the same posture as the sibling nixluks/nixfs projects: each test
# evaluates a real configuration through NixOS's own eval-config.nix (or system-manager's
# equivalent) and inspects what the module renders, or whether the build fails. Nothing here boots
# anything.
#
# Thin assembly: shared fixtures/helpers live in ./fixtures.nix; each coherent
# property group lives in its own file (same names, same details, same order as
# before). This file only concatenates them in the original order and exposes
# the single `eval-tests` derivation, unchanged.
#
# The claims worth failing CI over (files in order):
#
#   1. required-fields.nix: `arch`, `cores`, and `threads` have no default.
#   2. microarch.nix: arch/microarch consistency, both directions, plus the
#      unknown-level type guard.
#   3. topology.nix: `threads < cores` fails; `==` and `>` build fine.
#   4. core-types.nix: the two groups' sums, each direction.
#   5. catalogue.nix: exactly four x86-64 levels, documented features, no
#      aarch64 key, scheduler flavours.
#   6. (type guard lives in microarch.nix): a value the catalogue does not
#      define fails by TYPE.
#   7. packages.nix (x86_64-linux only): per-plane package contract.
#   8. backend-parity.nix + examples.nix: both backends agree; shipped
#      examples evaluate.
{
  pkgs,
  lib,
  nixpkgs,
  system,
  nixcpuModule,
  nixcpuNixosPackagesModule,
  nixcpuSystemManagerPackagesModule,
  systemManagerLib,
}:

let
  fixtures = import ./fixtures.nix {
    inherit
      pkgs
      lib
      nixpkgs
      system
      nixcpuModule
      nixcpuNixosPackagesModule
      nixcpuSystemManagerPackagesModule
      systemManagerLib
      ;
  };

  requiredFields = import ./required-fields.nix {
    inherit (fixtures)
      nixosBuildFails
      symmetricBase
      hybridBase
      aarch64Base
      check
      ;
  };

  microarch = import ./microarch.nix {
    inherit lib;
    inherit (fixtures)
      nixosBuildFails
      symmetricBase
      aarch64Base
      check
      ;
  };

  topology = import ./topology.nix {
    inherit (fixtures) nixosBuildFails symmetricBase check;
  };

  coreTypes = import ./core-types.nix {
    inherit lib;
    inherit (fixtures)
      nixosBuildFails
      hybridBase
      symmetricBase
      check
      ;
  };

  catalogue = import ./catalogue.nix {
    inherit lib;
    inherit (fixtures) catalogue check;
  };

  packages = import ./packages.nix {
    inherit lib;
    inherit (fixtures)
      nixosIntelCapabilities
      nixosAmdCapabilities
      smIntelCapabilities
      intelCapabilities
      nixosPackagesBuildFails
      smPackagesBuildFails
      check
      ;
  };

  backendParity = import ./backend-parity.nix {
    inherit lib;
    inherit (fixtures)
      nixosBuildFails
      smBuildFails
      symmetricBase
      hybridBase
      aarch64Base
      check
      ;
  };

  exampleResults = import ./examples.nix {
    inherit (fixtures)
      evaluates
      exampleSymmetric
      exampleHybrid
      exampleAarch64
      check
      ;
  };

  results =
    requiredFields
    ++ microarch
    ++ topology
    ++ coreTypes
    ++ catalogue
    ++ lib.optionals (system == "x86_64-linux") packages
    ++ backendParity
    ++ exampleResults;

  failed = builtins.filter (r: !r.ok) results;

  report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;
in
if failed != [ ] then
  throw ''
    nixcpu eval-tests FAILED (${toString (builtins.length failed)}/${toString (builtins.length results)}):
    ${report}
  ''
else
  {
    # Depending on `passedCount` forces `results`, so the tests genuinely run under `nix flake check`
    # rather than merely being defined.
    eval-tests =
      pkgs.runCommand "nixcpu-eval-tests" { passedCount = toString (builtins.length results); }
        ''
          echo "all $passedCount nixcpu eval tests passed"
          touch $out
        '';
  }
