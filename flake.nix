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

  outputs = { self, nixpkgs, system-manager }:
    let
      lib = nixpkgs.lib;
      supportedSystems = [ "x86_64-linux" "aarch64-linux" ];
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

      checks = forAllSystems (system:
        import ./checks {
          pkgs = pkgsFor system;
          inherit lib nixpkgs system;
          nixcpuModule = self.nixosModules.nixcpu;
          nixcpuNixosPackagesModule = self.nixosModules.packages;
          nixcpuSystemManagerPackagesModule = self.systemManagerModules.packages;
          systemManagerLib = system-manager.lib;
        });

      formatter = forAllSystems (system: (pkgsFor system).nixpkgs-fmt);
    };
}
