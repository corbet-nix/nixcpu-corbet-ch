# nixcpu

`nixcpu` declares a host's CPU facts as pure data — instruction-set family, the x86-64 psABI
microarchitecture level the host's own kernel and toolchain are built to require, physical-core and
logical-thread topology (including Intel P/E asymmetry), and scheduler flavour — and provides
explicit, off-by-default capability backends that realize selected CPU packages on NixOS and on
system-manager (Arch).

## What the repository does

The repository owns the CPU domain of a family of small, independently usable NixOS modules. The
facts module is shaped to be the Level-1 `resources.cpu` fact of `nixhost`, in the same way
`nixstorage`'s `disks` and `nixiam`'s `posix` each own one resource. The facts module is pure data:
it takes no `pkgs`, defines no services, reads no `/proc/cpuinfo`, and performs no CPU tuning.

Package realization is deliberately separate. `nixosModules.packages` and
`systemManagerModules.packages` import a shared capability layer whose entries all default off. The
NixOS backend realizes microcode through the native `hardware.cpu.<vendor>.updateMicrocode` option
and installs diagnostics from nixpkgs; the system-manager backend publishes selected pacman package
names to `nixarch.packages.pacman`.

## Options

### Facts module (`modules/nixcpu.nix`)

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixcpu.enable` | `bool` | `false` | Enable declaring this host's CPU facts. |
| `nixcpu.arch` | `enum [ "x86_64" "aarch64" ]` | none (required when enabled) | Instruction-set family of the host's CPU. |
| `nixcpu.vendor` | `nullOr (enum [ "amd" "intel" ])` | `null` | CPU vendor, used only when an explicitly enabled capability needs vendor-specific software. |
| `nixcpu.execution` | `nullOr (enum [ "bare-metal" "virtual-machine" "container" ])` | `null` | How this operating system reaches its CPU. |
| `nixcpu.msrAvailable` | `bool` | `false` | Whether a usable `/dev/cpu/*/msr` interface exists for this host's own CPU. |
| `nixcpu.microarch` | `nullOr (enum [ "x86_64-v1" "x86_64-v2" "x86_64-v3" "x86_64-v4" ])` | `null` | x86-64 psABI level the host's own kernel and toolchain are built to require. |
| `nixcpu.features` | `nullOr (listOf str)` | `null` | Recorded CPU flags, as `/proc/cpuinfo` names them. |
| `nixcpu.cores` | `ints.positive` | none (required when enabled) | Physical CPU cores. |
| `nixcpu.threads` | `ints.positive` | none (required when enabled) | Logical CPUs the kernel schedules onto; must be `>= cores`. |
| `nixcpu.coreTypes` | `nullOr (submodule)` | `null` | Hybrid P/E core split; omitted for a symmetric CPU. |
| `nixcpu.scheduler` | `nullOr str` | `null` | Scheduler variant the kernel actually runs. |

`nixcpu.coreTypes` contains two groups, each with the following options:

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixcpu.coreTypes.performance` | `submodule` | none (required when `coreTypes` is set) | The high-throughput core group (Intel P-cores). |
| `nixcpu.coreTypes.performance.cores` | `ints.positive` | none | Physical cores in the performance group. |
| `nixcpu.coreTypes.performance.threadsPerCore` | `ints.positive` | none | Logical threads per core in the performance group. |
| `nixcpu.coreTypes.efficiency` | `submodule` | none (required when `coreTypes` is set) | The low-power core group (Intel E-cores). |
| `nixcpu.coreTypes.efficiency.cores` | `ints.positive` | none | Physical cores in the efficiency group. |
| `nixcpu.coreTypes.efficiency.threadsPerCore` | `ints.positive` | none | Logical threads per core in the efficiency group. |

### Capability options (`modules/packages/options.nix`)

These options exist when either package backend is imported; the facts-only module does not declare
them.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixcpu.capabilities.microcode.enable` | `bool` | `false` | Select one Intel or AMD early-boot microcode blob for a bare-metal x86 host. |
| `nixcpu.capabilities.telemetry.enable` | `bool` | `false` | Select `turbostat` for read-only frequency, residency, temperature, power, and throttling observation. |
| `nixcpu.capabilities.msr.enable` | `bool` | `false` | Select `msr-tools` once a usable MSR interface has been declared. |

### Read-only package outputs (`modules/packages/options.nix`)

These options are read-only results computed by the capability layer.

| Option | Type | Default | Purpose |
|---|---|---|---|
| `nixcpu.packages.want` | `listOf attrs` | computed (read-only, internal) | Resolved package entries from `lib/package-catalogue.nix`. |
| `nixcpu.packages.packageNames` | `listOf str` | computed (read-only) | Selected nixpkgs attribute paths for NixOS system packages. |
| `nixcpu.packages.archPackages` | `listOf str` | computed (read-only) | Selected official-repository pacman package names. |
| `nixcpu.packages.bootMicrocode.archPackage` | `nullOr str` | computed (read-only) | Selected native microcode package for an Arch boot path, or `null`. |
| `nixcpu.packages.bootMicrocode.vendor` | `nullOr (enum [ "amd" "intel" ])` | computed (read-only) | Vendor selected for early boot microcode, or `null`. |

## Assertions

The facts module asserts, when `nixcpu.enable` is true:

- `nixcpu.microarch` may only name an x86-64 psABI level when `nixcpu.arch = "x86_64"`. Both fields
  are forced unconditionally before the comparison, so an unset `arch` and an out-of-catalogue
  `microarch` surface here.
- `nixcpu.threads >= nixcpu.cores`.
- When `nixcpu.coreTypes` is set, the two groups' `cores` sum to `nixcpu.cores`, and the sum of each
  group's `cores * threadsPerCore` equals `nixcpu.threads`.

The capability layer asserts:

- Any enabled capability requires `nixcpu.enable`.
- `nixcpu.capabilities.microcode.enable` requires `nixcpu.execution = "bare-metal"`,
  `nixcpu.arch = "x86_64"`, and a non-null `nixcpu.vendor`.
- `nixcpu.capabilities.telemetry.enable` requires a bare-metal `x86_64` host.
- `nixcpu.capabilities.msr.enable` requires a bare-metal `x86_64` host with
  `nixcpu.msrAvailable = true`.

The NixOS package backend additionally asserts that every selected nixpkgs attribute path exists in
the evaluated `pkgs`.

## Catalogue

`lib.catalogue.microarchLevels` contains the four-level x86-64 psABI scheme as data:

| Level | Requires (subset) | Representative silicon |
|---|---|---|
| `x86_64-v1` | `cmov`, `sse2`, `syscall` | AMD K8 and Intel Prescott (2003) onward — the baseline |
| `x86_64-v2` | `popcnt`, `sse4_2`, `cx16` | Intel Nehalem (2008)+, AMD Bulldozer (2011)+, AMD Jaguar (2013)+ |
| `x86_64-v3` | `avx2`, `bmi2`, `fma` | Intel Haswell (2013)+, AMD Excavator (2015)+, AMD Zen (2017)+; Zen 1–3 top out here |
| `x86_64-v4` | `avx512f`, `avx512bw` | Intel Skylake-X (2017)+, Intel Ice Lake (2019)+, AMD Zen 4 (2022)+ |

Each entry also carries `gccMarch` and a `representativeSilicon` description. There is no
`aarch64-vN` key.

`nixcpu.features` records flags that a psABI level cannot state; a consumer such as `nixkernel`
can refuse a kernel build at evaluation when a required flag is missing from a recorded list.
Nothing in this module cross-checks `features` against `microarch`.

`lib.catalogue.schedulerFlavours` documents `eevdf` (mainline default since Linux 6.6) and `bore`
(a community patch layered on top of EEVDF). Both entries list the same `knownFeatures` flag names.
`nixcpu.scheduler` remains an open `nullOr str`, not a closed enum.

## Usage

```nix
{
  inputs.nixcpu.url = "git+https://git.corbet.ch/corbet-nix/nixcpu-corbet-ch.git";

  outputs = { self, nixpkgs, nixcpu, ... }: {
    nixosConfigurations.host-a = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        nixcpu.nixosModules.packages
        {
          nixcpu = {
            enable = true;
            arch = "x86_64";
            vendor = "amd";
            execution = "bare-metal";
            microarch = "x86_64-v3";
            cores = 12;
            threads = 24;
            capabilities.microcode.enable = true;
          };
        }
      ];
    };
  };
}
```

Use `nixcpu.nixosModules.default` (or `nixcpu.systemManagerModules.default`) for the facts module
alone, without the capability and package options.

Reading the catalogue without evaluating a configuration:

```nix
let
  levels = nixcpu.lib.catalogue.microarchLevels;
in
levels."x86_64-v3".requiredFeatures
# [ "avx" "avx2" "bmi1" "bmi2" "f16c" "fma" "lzcnt" "movbe" "osxsave" ]
```

## Outputs

| Plane | Output | Contents |
|---|---|---|
| NixOS | `nixosModules.nixcpu`, `nixosModules.default` | Facts module: options and assertions, no `pkgs`. |
| NixOS | `nixosModules.packages` | Facts module plus capability options; microcode through `hardware.cpu.<vendor>.updateMicrocode`, diagnostics from nixpkgs. |
| system-manager | `systemManagerModules.nixcpu`, `systemManagerModules.default` | The same facts module. |
| system-manager | `systemManagerModules.packages` | Facts module plus capability options; selected pacman names assigned to `nixarch.packages.pacman`. |
| nix-darwin | `darwinModules.nixcpu`, `darwinModules.default` | Facts module alias; not exercised by a real nix-darwin evaluation in the checks. |
| any | `lib.catalogue` | `microarchLevels` and `schedulerFlavours`. |
| any | `lib.packageCatalogue` | The microcode, telemetry, and MSR package entries. |
| `x86_64-linux` | `checks.x86_64-linux.eval-tests` | The eval-time test derivation. |
| `x86_64-linux` | `formatter` | `nixfmt-rfc-style`. |

## Checks and tests

`checks/default.nix` assembles one derivation, `checks.<system>.eval-tests`, from eval-time cases
that run real configurations through NixOS `eval-config.nix` or system-manager's
`makeSystemConfig` and inspect the rendered options or the evaluation failure. Nothing boots.

The 41 cases are grouped as follows:

| File | Cases | Verifies |
|---|---|---|
| `checks/required-fields.nix` | 7 | `arch`, `cores`, and `threads` have no default and each fails the build when unset; a disabled declaration forces none of them; valid symmetric, hybrid, and aarch64 declarations build. |
| `checks/microarch.nix` | 6 | An x86-64 `microarch` on an aarch64 host fails; matching and absent `microarch` build; an unknown level fails by type; `features` accepts a list and rejects a bare string. |
| `checks/topology.nix` | 3 | `threads < cores` fails; `threads == cores` and `threads > cores` build. |
| `checks/core-types.nix` | 4 | Each `coreTypes` sum mismatch fails; balanced sums and an absent `coreTypes` build. |
| `checks/catalogue.nix` | 6 | Exactly four x86-64 levels, no aarch64 key, the documented v1/v3/v4 feature facts, and identical BORE/EEVDF known features. |
| `checks/packages.nix` | 7 | Vendor microcode uses the native NixOS option and publishes the matching `bootMicrocode` result; diagnostics resolve through nixpkgs; the system-manager backend publishes the same pacman names; microcode on a VM, telemetry in a container, and MSR without an interface fail. |
| `checks/backend-parity.nix` | 5 | NixOS and system-manager agree on a valid declaration and on the arch/microarch, topology, and `coreTypes` failure modes. |
| `checks/examples.nix` | 3 | Each of the three shipped examples evaluates. |

`checks/default.nix` includes the package cases only when `system == "x86_64-linux"`.

The flake declares `x86_64-linux` as its only supported system for `checks` and `formatter`. The
modules themselves are not system-scoped.

CI is configured in `.ci/ccid.toml` and driven by `.ci/run-cached.sh`. The `verify` job (workflow
`ci`, on pushes to `main` and pull requests) selects the `native` and `list` checks; the `heavy` job
(workflow `heavy`, `workflow_dispatch` only) selects `all-systems`. The script accepts
`native,eval,list`, `native,list`, or `all-systems`, runs `ccid cached` for each selected check, and
requires a non-empty `.ccid/results/<check>.jsonl`.

## Integration with sibling repositories

The only flake inputs are `nixpkgs` (`nixos-unstable`) and `system-manager`, both used by the
checks and formatter. `system-manager.inputs.nixpkgs` follows this flake's `nixpkgs`. The repository
takes no nix\* family repository as a flake input, and no sibling nix\* repository lists it as an
input.

The integration contracts are option-value only:

- `nixhost` is the umbrella namespace whose Level-1 `resources.cpu` fact this module's fields are
  shaped to provide.
- The system-manager package backend assigns `nixarch.packages.pacman`. The flake does not depend
  on `nixarch`; `checks/fixtures.nix` supplies a minimal stub of that option.
- `nixcpu.packages.bootMicrocode.archPackage` is the read-only contract for an Arch boot path, so a
  host does not repeat an Intel or AMD package name in its boot declaration.
- `nixkernel` is the consumer described for `microarch`, `vendor`, and `features`; it can refuse a
  kernel level the declared CPU cannot run.
- Cloud capacity facts (vCPUs, sustained CPU fractions, credits, provider platform guarantees)
  belong to `nixvps`; power policy belongs to `nixpower`.

The facts module follows the pure-data boundary of `nixiam`'s `posix` module, and the package
catalogue follows the nixgpu/nixfs two-name-channel shape (`nixpkgs` and `arch` names per entry).

## Repository layout

| Path | Purpose |
|---|---|
| `flake.nix` | Flake entry point: facts modules, package backends, catalogues, checks, and formatter. |
| `modules/nixcpu.nix` | Facts module: options and consistency assertions. |
| `modules/packages/options.nix` | Capability options and read-only package outputs. |
| `modules/packages/nixos.nix` | NixOS capability backend. |
| `modules/packages/system-manager.nix` | system-manager capability backend. |
| `lib/catalogue.nix` | Microarchitecture-level and scheduler-flavour data. |
| `lib/package-catalogue.nix` | Microcode, telemetry, and MSR package entries. |
| `lib/resolve.nix` | Resolves entries into nixpkgs and pacman name lists. |
| `examples/host` | Symmetric-topology example. |
| `examples/hybrid-laptop` | P/E-asymmetric example using `coreTypes`. |
| `examples/aarch64-host` | aarch64 example with no `microarch`. |
| `checks/` | Eval-time cases listed above. |
| `docs/index.md` | Design walkthrough. |
| `experiments/` | Open questions and method sketches. |
| `studies/` | Written-up findings; currently none. |
| `.ci/` | ccid check selection and runner script. |

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
