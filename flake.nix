{
  description = "The CPU domain: instruction-set family, the x86-64 microarchitecture level a host's own kernel/toolchain is built to require, physical-core/logical-thread topology (including P/E asymmetry), and scheduler flavour, declared once per host as nixhost's own Level-1 resources.cpu fact. Pure data -- no pkgs, no kernel builds, no scheduler tuning.";

  inputs = {
    # Used by `checks` only. The module takes no `pkgs` argument and never references this input,
    # so a consumer that does not follow it pays no second nixpkgs.
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Also used by `checks` only (backend-parity eval tests) -- the module itself is exported
    # unchanged for both backends, see modules/nixcpu.nix's own header for why that costs nothing
    # to be true here.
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
      # ---------------------------------------------------------------
      # The same file on every backend -- not a convenience, the whole point. This module has no
      # `pkgs` argument and does nothing but declare options and assertions, so there is no
      # backend-specific installer to write and nothing for the backends to disagree about. See
      # modules/nixcpu.nix's own header for the "pure data" boundary this rests on.
      #
      # `darwinModules` is not backed by a nix-darwin input or a check in this repo's own CI --
      # pulling one in would give this domain a dependency on a much larger closure for a module
      # that touches nothing nix-darwin-specific. nix-darwin's own module system accepts the same
      # bare `options`/`config.assertions` primitives this file uses and nothing else, so the
      # alias is offered on that reasoning rather than omitted on an equally untested claim in the
      # other direction -- see experiments/README.md for the open question this leaves, the same
      # one every other pure-data repo in this family documents for its own darwinModules alias.
      # ---------------------------------------------------------------
      nixosModules.nixcpu = ./modules/nixcpu.nix;
      nixosModules.default = self.nixosModules.nixcpu;
      systemManagerModules.nixcpu = ./modules/nixcpu.nix;
      systemManagerModules.default = self.systemManagerModules.nixcpu;
      darwinModules.nixcpu = ./modules/nixcpu.nix;
      darwinModules.default = self.darwinModules.nixcpu;

      # The catalogue, exposed so a consumer can inspect or validate against it without evaluating
      # a NixOS/system-manager/nix-darwin configuration at all -- same reason nixfs exposes
      # `lib.catalogue` and nixluks exposes `lib.devicePathType`.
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
