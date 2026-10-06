# SPDX-License-Identifier: MIT OR Apache-2.0
{
  description = "The CPU domain: declared CPU facts plus explicit microcode and diagnostics capabilities, realized through native NixOS and system-manager backends without CPU tuning.";

  inputs = {
    # checks-only: the module itself takes no `pkgs` and never references this input, so a
    # consumer that doesn't follow it pays no second nixpkgs.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # checks-only: backend-parity eval tests. The module is exported unchanged for both backends.
    system-manager.url = "github:numtide/system-manager";
    system-manager.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      system-manager,
    }:
    let
      lib = nixpkgs.lib;
      # ONLY THE SYSTEM THESE CHECKS CAN GENUINELY BE BUILT ON, which is the narrower claim and the
      # honest one. Every check below is a real derivation, and an aarch64-linux derivation cannot
      # be built by an x86_64 runner, so declaring aarch64 bought no coverage whatsoever: a bare
      # `nix flake check` answered with "The check omitted these incompatible systems:
      # aarch64-linux" and exited 0, and CI reported green having evaluated half of what this flake
      # claimed.
      #
      # Keeping aarch64 and dropping `--all-systems` is the worse trade and the one this family
      # refuses. Narrow the claim, keep the check strict -- see .github/workflows/ci.yml.
      #
      # Nothing else narrows. The modules take no `pkgs` and are plain options and assertions,
      # available to a consumer on any system, and `arch = "aarch64"` remains a perfectly valid
      # declared CPU fact -- that is data about the host being described, not a platform this flake
      # has to be evaluated on. Only `checks` and `formatter` were ever system-scoped here.
      supportedSystems = [ "x86_64-linux" ];
      forAllSystems = lib.genAttrs supportedSystems;
      pkgsFor = system: import nixpkgs { inherit system; };
    in
    {
      # One facts file for all three backends: no `pkgs` argument, only options/assertions. The
      # capability backends below are deliberately separate real implementations, following the
      # family contract: NixOS realizes microcode natively while system-manager publishes pacman
      # names to nixarch. `darwinModules` remains facts-only.
      nixosModules.nixcpu = ./modules/nixcpu.nix;
      nixosModules.default = self.nixosModules.nixcpu;
      nixosModules.packages = ./modules/packages/nixos.nix;
      systemManagerModules.nixcpu = ./modules/nixcpu.nix;
      systemManagerModules.default = self.systemManagerModules.nixcpu;
      systemManagerModules.packages = ./modules/packages/system-manager.nix;
      darwinModules.nixcpu = ./modules/nixcpu.nix;
      darwinModules.default = self.darwinModules.nixcpu;

      # Exposed directly so a consumer can inspect or validate these data sets without evaluating a
      # full config. catalogue is CPU identity; packageCatalogue is the explicit capability superset.
      lib = {
        catalogue = import ./lib/catalogue.nix { };
        packageCatalogue = import ./lib/package-catalogue.nix { };
      };

      checks = forAllSystems (
        system:
        import ./checks {
          pkgs = pkgsFor system;
          inherit lib nixpkgs system;
          nixcpuModule = self.nixosModules.nixcpu;
          nixcpuNixosPackagesModule = self.nixosModules.packages;
          nixcpuSystemManagerPackagesModule = self.systemManagerModules.packages;
          systemManagerLib = system-manager.lib;
        }
      );

      formatter = forAllSystems (system: (pkgsFor system).nixfmt-rfc-style);
    };
}
