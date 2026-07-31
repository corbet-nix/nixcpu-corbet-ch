{
  description = "The CPU domain: instruction-set family, the x86-64 microarchitecture level a host's own kernel/toolchain is built to require, physical-core/logical-thread topology (including P/E asymmetry), and scheduler flavour, declared once per host as nixhost's own Level-1 resources.cpu fact. Pure data -- no pkgs, no kernel builds, no scheduler tuning.";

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
      # One file for all three backends: no `pkgs` argument, only options/assertions, so there is
      # no backend-specific installer to write. `darwinModules` has no nix-darwin input or CI
      # check here (would pull in a much larger closure for nothing darwin-specific), offered
      # untested because nix-darwin's module system accepts the same bare options/assertions.
      nixosModules.nixcpu = ./modules/nixcpu.nix;
      nixosModules.default = self.nixosModules.nixcpu;
      systemManagerModules.nixcpu = ./modules/nixcpu.nix;
      systemManagerModules.default = self.systemManagerModules.nixcpu;
      darwinModules.nixcpu = ./modules/nixcpu.nix;
      darwinModules.default = self.darwinModules.nixcpu;

      # Exposed directly so a consumer can inspect or validate it without evaluating a full config.
      lib.catalogue = import ./lib/catalogue.nix { };

      checks = forAllSystems (system:
        import ./checks {
          pkgs = pkgsFor system;
          inherit lib nixpkgs system;
          nixcpuModule = self.nixosModules.nixcpu;
          systemManagerLib = system-manager.lib;
        });

      formatter = forAllSystems (system: (pkgsFor system).nixpkgs-fmt);
    };
}
