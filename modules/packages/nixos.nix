# SPDX-License-Identifier: MIT OR Apache-2.0
# NixOS realization of nixcpu capabilities. Microcode is deliberately a native NixOS option,
# because that is what places it in the early boot path; the remaining entries are ordinary
# diagnostic packages. Power policy remains nixpower's concern.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.nixcpu;
  selected = cfg.packages;

  path = name: lib.splitString "." name;
  resolves = name: lib.hasAttrByPath (path name) pkgs;
  missing = lib.filter (name: !(resolves name)) selected.packageNames;
in
{
  imports = [
    ../nixcpu.nix
    ./options.nix
  ];

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = missing == [ ];
        message = ''
          nixcpu: ${toString (builtins.length missing)} selected nixpkgs package(s) do not exist:
          ${lib.concatStringsSep ", " missing}. Fix lib/package-catalogue.nix rather than pinning a
          host to an older nixpkgs revision.
        '';
      }
    ];

    environment.systemPackages = map (name: lib.getAttrFromPath (path name) pkgs) selected.packageNames;

    hardware.cpu.intel.updateMicrocode = lib.mkIf (
      cfg.capabilities.microcode.enable && cfg.vendor == "intel"
    ) true;
    hardware.cpu.amd.updateMicrocode = lib.mkIf (
      cfg.capabilities.microcode.enable && cfg.vendor == "amd"
    ) true;
  };
}
