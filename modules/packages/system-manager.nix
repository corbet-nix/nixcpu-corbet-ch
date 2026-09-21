# SPDX-License-Identifier: MIT OR Apache-2.0
# system-manager realization of nixcpu capabilities. nixarch owns the imperative-looking native
# pacman reconciliation; this module only supplies the selected package names. It never touches
# pkgs, which keeps Arch hardware integration on the native package manager.
{ config, lib, ... }:
let
  cfg = config.nixcpu;
in
{
  imports = [
    ../nixcpu.nix
    ./options.nix
  ];

  config = lib.mkIf (cfg.enable && cfg.packages.archPackages != [ ]) {
    nixarch.packages.pacman = cfg.packages.archPackages;
  };
}
