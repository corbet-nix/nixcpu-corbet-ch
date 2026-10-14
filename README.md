# nixcpu

**A CPU is not "16 cores" — it's instruction-set family, vendor, execution context, the
microarchitecture level its own kernel is built to require, physical cores vs. logical threads,
P/E-core asymmetry, and scheduler flavour. `nixcpu` declares those facts once per host, then
resolves explicitly selected boot firmware and diagnostics through native backends — never tuning.**

## What nixcpu is

The CPU domain: `nixhost`'s Level-1 `resources.cpu` fact, extracted to its own repo the same way
[`nixstorage`](https://github.com/corbet-nix/nixstorage-corbet-ch)'s `disks` and
[`nixiam`](https://github.com/corbet-nix/nixiam-corbet-ch)'s `posix` each own one corner of that
design rather than `nixhost` declaring everything inline. The base NixOS/system-manager/nix-darwin
module (`nixcpu.* = { ... }`) remains **pure data** — no `pkgs` argument, no
`systemd.services`, no kernel build, no scheduler tuning. Separate NixOS and system-manager
package backends consume an explicit capability selection: NixOS uses its native microcode option;
system-manager publishes native pacman package names to nixarch.

See [`docs/index.md`](docs/index.md) for the full design walkthrough — in particular, the real,
current failure this exists to close (a kernel package name encoding a boot-fatal CPU requirement
nothing else can check), why the arch/microarch assertion has to force both fields explicitly
(a plain `||` lets Nix's short-circuiting skip right past the very check it's supposed to run —
measured directly against this module, see `docs/index.md`), and why the module stays pure data on
purpose.

## Why this exists, concretely

A kernel built with `-march=x86-64-v3` does not run slower on a CPU that lacks full AVX2+BMI2+FMA —
it does not boot: an illegal-instruction fault in early boot code, before any handler exists to
catch it, taking down the whole machine rather than one process. That `-v3` requirement, today,
exists in exactly one place: the tail end of a kernel package name. Nothing states it as a fact a
build or an audit can check against the CPU it's about to run on. `nixcpu.microarch` is that fact.

The same gap exists one level up, in topology: "16 CPUs" conflates two different questions — how
many independent execution units does this host actually have (`cores`), and how many schedulable
slots does the kernel see (`threads`, inflated by SMT without adding real capacity)? A CPU quota or
`taskset` pin expressed in the wrong one silently over-subscribes a host by up to 2×, and a hybrid
Intel design (`coreTypes`) makes it worse still: a performance-core group and an efficiency-core
group are two different resources sharing one socket, not the same core at two speeds.

## The model

```nix
nixcpu = {
  enable = true;
  arch = "x86_64";                     # x86_64 | aarch64 -- no default
  vendor = "intel";                    # amd | intel | null -- no auto-detection
  execution = "bare-metal";            # bare-metal | virtual-machine | container
  msrAvailable = true;                  # required only before enabling the MSR capability
  microarch = "x86_64-v3";              # nullOr, restricted to lib.catalogue.microarchLevels' keys
  features = null;                      # nullOr (listOf str): recorded /proc/cpuinfo flags, see below
  cores = 12;                           # physical cores -- no default
  threads = 24;                         # logical threads, always >= cores -- no default
  scheduler = null;                     # nullOr str -- open-ended, see docs/index.md for why.
                                        # Left unset here on purpose: naming a kernel
                                        # scheduler flavour in the flagship example reads
                                        # as a recommendation, and this repo declares CPU
                                        # facts rather than tuning anything.

  # Only for hybrid P/E designs -- omit entirely for a symmetric CPU:
  coreTypes = {
    performance = { cores = 4; threadsPerCore = 1; };
    efficiency  = { cores = 4; threadsPerCore = 1; };
  };
};
```

`arch`, `cores`, and `threads` have **no default** — see each option's own description in
[`modules/nixcpu.nix`](modules/nixcpu.nix) for why: exactly the kind of per-host fact a declaration
exists to force someone to state, never to guess. Every field is checked below.

## The catalogue

[`lib.catalogue.microarchLevels`](lib/catalogue.nix) ships the four-level x86-64 psABI scheme as
plain data — what each level requires, and which real chips reach it:

| Level | Requires (subset) | Representative silicon |
|---|---|---|
| `x86_64-v1` | `cmov`, `sse2`, `syscall` | Any 64-bit x86 CPU since 2003 — the baseline |
| `x86_64-v2` | `popcnt`, `sse4_2`, `cx16` | Intel Nehalem (2008)+, AMD Jaguar/Bulldozer (2011)+ |
| `x86_64-v3` | `avx2`, `bmi2`, `fma` | Intel Haswell (2013)+, AMD Zen (2017)+ — Zen 1–3 top out here |
| `x86_64-v4` | `avx512f`, `avx512bw` | Intel Skylake-X (2017)+, AMD Zen 4 (2022)+ |

`features` is the recorded flag list (as /proc/cpuinfo and nixos-facter name them) for what a
psABI level cannot state: a kernel tuned for one CPU family (`-march=znver4`) needs flags beyond
`x86_64-v4`, and [nixkernel](https://git.corbet.ch/corbet-nix/nixkernel) refuses such a build at
evaluation unless every one of them is recorded here. It is a stated fact like every other field,
never read from the machine evaluating it.

`microarch` is restricted to exactly these four keys — there is no `aarch64-vN` value to even
choose by typo, because the catalogue defines none (ARM's own feature-level scheme is a different
specification this repo has no host to validate an entry against yet).

`lib.catalogue.schedulerFlavours` similarly documents `eevdf` (mainline default since Linux 6.6)
and `bore` (a community patch layered on top of it, not a replacement) — informational only;
`nixcpu.scheduler` itself stays an open string rather than a closed enum, because scheduler
variants are a fast-moving out-of-tree set this repo has no business gate-keeping.

## What's checked

- **`arch`/`microarch` consistency** — an x86-64 psABI level declared on an `aarch64` host is a
  hard build failure, and so is any `microarch` value outside the catalogue's own four levels.
  Both fields are *always* forced, unconditionally (see `docs/index.md` for exactly why a plain
  `||` isn't enough), not just when the other one happens to make the check relevant.
- **`threads >= cores`** — SMT only ever adds scheduling slots on top of a physical core, never
  removes one.
- **`coreTypes` sum consistency** — when declared, the two groups' `cores` must sum to the
  top-level `cores`, and their `cores * threadsPerCore` must sum to the top-level `threads`.

Every assertion is proven in both directions in `checks/default.nix` — it fires on the violation
and stays silent on everything that isn't one.

## Explicit capabilities and package selection

The vendor and execution facts do **not** install anything. Each capability defaults off and must
be named by the host that needs it:

```nix
nixcpu.capabilities = {
  microcode.enable = true; # bare-metal x86 only; exactly one Intel or AMD blob
  telemetry.enable = true; # turbostat, read-only observation
  msr.enable = true;       # msr-tools, only when /dev/cpu/*/msr is declared usable
};
```

`nixcpu.lib.packageCatalogue` contains the Intel, AMD, and neutral superset. A concrete host
receives only its selected closure: an Intel bare-metal host gets `intel-ucode`, an AMD
bare-metal host gets `amd-ucode`, and neither a VM nor a container receives guest microcode,
`turbostat`, or `msr-tools` by default. The NixOS backend realizes microcode through
`hardware.cpu.<vendor>.updateMicrocode`; the system-manager backend supplies the selected native
package to nixarch, where mkinitcpio's `microcode` hook embeds it into the UKI/initramfs.

NixBoot consumes the system-manager backend's read-only
`nixcpu.packages.bootMicrocode.archPackage` output. A host therefore states its CPU vendor once;
it never repeats an Intel/AMD package name in its boot declaration.

## What this repo does NOT do

Stated plainly, because the omission is the design:

- It does **not** read `/proc/cpuinfo`, or verify a declared `microarch` against the CPU it happens
  to be evaluated on. See [`experiments/002`](experiments/README.md) for why that verification
  belongs in a separate consumer, not here.
- It does **not** select, configure, or build a kernel package. That is
  [nixkernel](https://git.corbet.ch/corbet-nix/nixkernel), which reads `microarch`, `vendor` and
  `features` by option value and refuses a kernel level the declared CPU cannot run.
- It does **not** tune a scheduler, set a `sched_` sysctl, or write to
  `/sys/kernel/debug/sched/features`. `scheduler` is a declared fact about what already runs, never
  a knob that changes it.
- It does **not** tune an EPP/governor, enable turbo, load the `msr` kernel module, or invoke
  `wrmsr`. Those are power-policy or explicit operator actions, not package selection.
- It does **not** model cloud capacity as physical topology. vCPUs, sustained CPU fractions,
  credits, and provider CPU-platform guarantees belong to nixvps. A cloud guest may report Intel
  today and AMD tomorrow without making either vendor's microcode a guest package.

Every option here is an assertion of *intent* an operator states, checked for *internal*
consistency only — never against ground truth this module has no way to observe.

## Facts everywhere; package backends where they are real

`nixosModules.default` and `systemManagerModules.default` point at the exact same facts file,
proven identical in `checks/default.nix`'s backend-parity tests. `darwinModules.default` points at
the same file too, on the identical reasoning (no `pkgs`, no `systemd`, nothing NixOS-specific) —
but is not yet backed by a real `nix-darwin` evaluation in CI. `nixosModules.packages` and
`systemManagerModules.packages` are deliberately separate real implementations, because the
correct NixOS realization of microcode is a native option while the correct foreign-host
realization is a pacman package. See
[`experiments/001`](experiments/README.md#001--is-darwinmodulesnixcpu-actually-usable-or-just-a-plausible-looking-alias)
for exactly what's unproven and why the alias is offered anyway.

## Usage

```nix
{
  inputs.nixcpu.url = "git+https://git.corbet.ch/corbet-nix/nixcpu-corbet-ch.git?allRefs=1";

  outputs = { self, nixpkgs, nixcpu, ... }: {
    nixosConfigurations.example-host = nixpkgs.lib.nixosSystem {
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

Reading the catalogue without evaluating a configuration at all:

```nix
let
  levels = nixcpu.lib.catalogue.microarchLevels;
in
levels."x86_64-v3".requiredFeatures  # [ "avx" "avx2" "bmi1" "bmi2" "f16c" "fma" "lzcnt" "movbe" "osxsave" ]
```

## Outputs

| Plane | Output | Contents |
|---|---|---|
| NixOS | `nixosModules.nixcpu` / `nixosModules.default` | Shared facts module (`arch`/`microarch`/`features`/`cores`/`threads`/`coreTypes`/`scheduler` plus assertions; pure data, no `pkgs`) |
| NixOS | `nixosModules.packages` | Capability backend: microcode via the native `hardware.cpu.<vendor>.updateMicrocode` option, diagnostics via nixpkgs |
| system-manager (Arch) | `systemManagerModules.nixcpu` / `systemManagerModules.default` | The same facts file, unchanged (backend parity is checked) |
| system-manager (Arch) | `systemManagerModules.packages` | Capability backend: selected pacman package names published to nixarch (e.g. `intel-ucode`, `turbostat`, `msr-tools`) |
| nix-darwin | `darwinModules.nixcpu` / `darwinModules.default` | Facts-only alias of the same file; not backed by a real `nix-darwin` evaluation in CI (see `experiments/001`) |
| any | `lib.catalogue` / `lib.packageCatalogue` | The x86-64 microarch-level catalogue plus scheduler reference data; the Intel/AMD/neutral package superset |
| CI (`x86_64-linux` only) | `checks` | `eval-tests`: every assertion proven in both directions, catalogue facts, all three examples, NixOS/system-manager backend parity |
| any | `formatter` | `nixfmt-rfc-style` |

## Status

Evaluation coverage: `nix flake check --no-build` passes on `x86_64-linux`
(41 eval assertions forced at evaluation; builds skipped — the only system
the checks claim). Not yet proven: full `nix flake check` with builds, Infra
consumer evaluation, and a real `nix-darwin` evaluation behind
`darwinModules` (see `experiments/001`).

## Repository layout

| Path | Purpose |
|---|---|
| `flake.nix` | Flake entry point: shared facts modules plus explicit NixOS/system-manager package backends, and public catalogues. |
| `modules/nixcpu.nix` | The module: the `arch`/`microarch`/`cores`/`threads`/`coreTypes`/`scheduler` option surface and the consistency assertions. Pure data — see its own header. |
| `modules/packages/` | Shared capability selection plus separate NixOS and system-manager realizers. |
| `lib/catalogue.nix` | The x86-64 microarchitecture-level catalogue and the scheduler-flavour reference data. |
| `lib/package-catalogue.nix` | Vendor and neutral CPU package superset, resolved per host and plane. |
| `examples/host` | A generic, symmetric-topology example (the common AMD-desktop/server case). |
| `examples/hybrid-laptop` | A generic P/E-asymmetric example, exercising `coreTypes`. |
| `examples/aarch64-host` | A generic aarch64 example with no `microarch` at all. |
| `checks/` | Eval-time tests: every assertion proven in both directions, the catalogue's own facts checked, all three examples evaluated, and NixOS/system-manager backend parity. |
| `docs/index.md` | The design walkthrough: the package-name problem, what each fact buys, and why the module stays pure data. |
| `experiments/` | Open questions and runnable trials — see [`experiments/README.md`](experiments/README.md). |
| `studies/` | Written investigations, once one of the experiments above closes — see [`studies/README.md`](studies/README.md). |

## Related projects

Part of the same small, independently-usable NixOS module family:
[nixiam](https://github.com/corbet-nix/nixiam-corbet-ch) (the pure-data, no-`pkgs` boundary this
repo's own `modules/nixcpu.nix` copies deliberately, down to the two reasons in its header for why
that boundary is load-bearing), and
[nixfs](https://github.com/corbet-nix/nixfs-corbet-ch) (the `lib/catalogue.nix` "facts as data"
shape this repo's own catalogue follows). `nixcpu` has no dependency on any of them, or on the
`nixhost` namespace design it slots into as a Level-1 resource — it is a leaf domain, read
defensively by whatever composes it, never the other way around.

## Licence

Outbound licence is `MIT OR Apache-2.0`. See `LICENSE-MIT` and `LICENSE-APACHE`; every source file carries `SPDX-License-Identifier: MIT OR Apache-2.0`.
