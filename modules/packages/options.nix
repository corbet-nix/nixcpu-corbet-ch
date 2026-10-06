# SPDX-License-Identifier: MIT OR Apache-2.0
# Shared capability selection for nixcpu's package backends. This layer still has no `pkgs`
# argument and installs nothing: NixOS and system-manager each consume its read-only result in
# their own implementation. That keeps CPU identity separate from package realization while
# making the vendor choice live in exactly one declared fact, `nixcpu.vendor`.
{ config, lib, ... }:
let
  cfg = config.nixcpu;
  catalogue = import ../../lib/package-catalogue.nix { };
  resolve = import ../../lib/resolve.nix { inherit lib; };

  capabilityNames = lib.attrNames catalogue;
  enabledCapabilities = lib.filter (name: cfg.capabilities.${name}.enable) capabilityNames;
  anyCapabilityEnabled = enabledCapabilities != [ ];

  withIdentity =
    entry:
    entry
    // {
      name = if (entry.arch or null) != null then entry.arch else entry.nixpkgs;
    };

  neutralEntries = capability: map withIdentity (catalogue.${capability}.neutral.packages or [ ]);

  microcodeEntry =
    if cfg.capabilities.microcode.enable && cfg.vendor != null then
      withIdentity catalogue.microcode.vendors.${cfg.vendor}.package
    else
      null;

  selectedEntries = lib.unique (
    lib.concatMap neutralEntries (lib.filter (name: name != "microcode") enabledCapabilities)
    ++ lib.optional (microcodeEntry != null) microcodeEntry
  );

  selectedMicrocodePackage = if microcodeEntry == null then null else microcodeEntry.arch;
in
{
  options.nixcpu = {
    capabilities = lib.genAttrs capabilityNames (name: {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          ${catalogue.${name}.summary}

          Off by default. CPU software can change boot behavior or expose privileged hardware
          interfaces, so a CPU fact alone must never pull in a package.
        '';
      };
    });

    packages = {
      want = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        readOnly = true;
        internal = true;
        description = "Resolved package entries from lib/package-catalogue.nix.";
      };

      packageNames = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        readOnly = true;
        description = ''
          Selected nixpkgs attribute paths for ordinary NixOS system packages. Microcode is absent
          here because the NixOS backend realizes it through hardware.cpu.<vendor>.updateMicrocode.
        '';
      };

      archPackages = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        readOnly = true;
        description = ''
          Selected official-repository pacman packages. The system-manager backend feeds this list
          to nixarch's reconciler; NixBoot reads bootMicrocode.archPackage from the same selection.
        '';
      };

      bootMicrocode = {
        archPackage = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          readOnly = true;
          description = ''
            The selected native microcode package for an Arch boot path, or null when the
            microcode capability is disabled. NixBoot consumes this read-only contract rather than
            asking each host to repeat an Intel/AMD package name.
          '';
        };

        vendor = lib.mkOption {
          type = lib.types.nullOr (
            lib.types.enum [
              "amd"
              "intel"
            ]
          );
          readOnly = true;
          description = "Vendor selected for early boot microcode, or null when none is selected.";
        };
      };
    };
  };

  config = {
    assertions = [
      {
        assertion = !anyCapabilityEnabled || cfg.enable;
        message = ''
          nixcpu enables one or more package capabilities while nixcpu.enable is false. Declare the
          CPU facts first; a package selection without an owned CPU identity is not actionable.
        '';
      }
    ]
    ++ lib.optionals cfg.capabilities.microcode.enable [
      {
        assertion = cfg.execution == "bare-metal";
        message = ''
          nixcpu.capabilities.microcode.enable requires nixcpu.execution = "bare-metal". A virtual
          machine's hypervisor owns microcode, and a container shares the outer host's kernel.
        '';
      }
      {
        assertion = cfg.arch == "x86_64";
        message = "nixcpu.capabilities.microcode.enable is currently an x86_64 Intel/AMD capability.";
      }
      {
        assertion = cfg.vendor != null;
        message = ''
          nixcpu.capabilities.microcode.enable requires nixcpu.vendor = "intel" or "amd" so the
          boot artifact has exactly one vendor blob.
        '';
      }
    ]
    ++ lib.optionals cfg.capabilities.telemetry.enable [
      {
        assertion = cfg.execution == "bare-metal" && cfg.arch == "x86_64";
        message = ''
          nixcpu.capabilities.telemetry.enable requires a bare-metal x86_64 host. Do not install
          turbostat as a default cloud-guest or container package.
        '';
      }
    ]
    ++ lib.optionals cfg.capabilities.msr.enable [
      {
        assertion = cfg.execution == "bare-metal" && cfg.arch == "x86_64" && cfg.msrAvailable;
        message = ''
          nixcpu.capabilities.msr.enable requires a bare-metal x86_64 host with
          nixcpu.msrAvailable = true. This capability never loads the msr kernel module or invokes
          wrmsr; it only declares the tools once that interface is known to be available.
        '';
      }
    ];

    nixcpu.packages.want = selectedEntries;
    nixcpu.packages.packageNames = resolve.packageNames selectedEntries;
    nixcpu.packages.archPackages = resolve.archPackages selectedEntries;
    nixcpu.packages.bootMicrocode.archPackage = selectedMicrocodePackage;
    nixcpu.packages.bootMicrocode.vendor =
      if selectedMicrocodePackage == null then null else cfg.vendor;
  };
}
