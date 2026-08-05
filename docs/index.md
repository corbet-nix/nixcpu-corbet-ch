# nixcpu: the design walkthrough

This page is the reader-facing walkthrough of why this repo exists and how its pieces fit
together. The option-by-option contract is
[`modules/nixcpu.nix`](../modules/nixcpu.nix)'s own header and each option's own description; the
catalogue facts are [`lib/catalogue.nix`](../lib/catalogue.nix).

## The problem: a CPU's most load-bearing fact lives inside a package name

A real host's CPU is described today, if at all, in exactly one place: a kernel package name.
`linux-cachyos-latest-lto-x86_64-v3` says, in nine characters at the end, that this kernel will not
run correctly on a CPU that lacks full AVX2, BMI2, and FMA. Nothing else says that. Not a comment,
not an option, not a fact any tooling can read back and check against the machine it's about to
run on.

That would be a merely untidy state of affairs if the failure mode were "runs a bit slower". It
isn't. A userspace binary compiled for an instruction-set level the CPU doesn't have takes a
`SIGILL` — caught, logged, one process dies. A **kernel** built the same way can hit the missing
instruction in early boot code, before a single signal handler exists anywhere in the system to
catch anything. The failure is not "degraded" — it is "does not boot", on hardware that otherwise
works perfectly well.

`nixcpu` exists because that gap is real and current, not hypothetical: a genuine host
runs exactly this kernel flavour today, and the requirement it silently carries exists
nowhere a machine can check it.

## What a CPU actually needs declared, and why each fact earns its place

**Instruction-set family (`arch`).** The most basic fork in the road — `x86_64` or `aarch64` — and
the one every other fact here is conditioned on. A deployment with all-x86_64 hosts today and a
`nix-darwin`-managed Apple Silicon Mac arriving soon needs this stated, not assumed, or the day
that Mac joins, every downstream fact this repo declares is silently wrong for it.

**Microarchitecture level (`microarch`).** Not "what the silicon is capable of" — what a host's
*own kernel and toolchain are actually built to require*. See [`lib/catalogue.nix`](../lib/catalogue.nix)
for the four-level x86-64 psABI scheme this restricts to (`x86_64-v1` through `v4`) and exactly
which CPU feature flags each level needs. This is the fact the package-name problem above exists
to fix: state it once, in a form a build or an audit can actually compare against a CPU's real
`/proc/cpuinfo` flags, instead of leaving it embedded in a string nothing parses.

**Topology (`cores`, `threads`, `coreTypes`).** "16 CPUs" is not one fact, it's an answer to two
different questions wearing one number: how many independent execution units does this host
genuinely have (`cores`), and how many schedulable slots does the kernel see (`threads`, which SMT
inflates without adding real capacity)? A CPU quota or a `taskset` pin expressed in the wrong one of
those two numbers silently over-subscribes a host by up to 2×. It gets worse on a hybrid Intel
design: a performance-core group and an efficiency-core group are not the same kind of core at two
speeds, they're two different resources sharing one socket, and `coreTypes` is what lets a
scheduling policy elsewhere ask for the right one instead of a bare number that means two different
things depending on where a task happens to land.

**Scheduler flavour (`scheduler`).** CachyOS ships kernels running BORE, a community patch layered
on top of EEVDF (mainline since Linux 6.6) — and both expose the *identical* `/sys/kernel/debug/sched/features`
flag names (`PLACE_LAG`, `RUN_TO_PARITY`, ...). A tool that reads those flags to decide "is this the
patched scheduler" cannot tell BORE from vanilla EEVDF; only a declared fact can. Left as an open
string, not a closed enum, because — unlike the four-level psABI scheme above, one fixed
specification several vendors co-author — scheduler variants are an open, fast-moving set of
out-of-tree patches this repo has no business gate-keeping.

## Facts remain pure; explicit capability backends realize packages

See [`modules/nixcpu.nix`](../modules/nixcpu.nix)'s own header for the full argument — it mirrors
nixiam's `posix.nix` deliberately, down to the two reasons the
boundary is load-bearing rather than a style preference. The short version: a fact registry meant
to be imported by every host whose CPU matters to something else, including a 1 GB memory-hardened
VPS with nothing to spare for a service it doesn't need, has to cost an importer nothing. The
moment it grows a `/proc/cpuinfo` scraper or a scheduler-tuning unit "just this once," that stops
being true for every future importer, permanently.

**Say plainly what this repo does not do, because the omission is the design, not an unfinished
part of it:** the base `nixcpu` facts module does not read `/proc/cpuinfo`. It does not verify a declared `microarch`
against the CPU it happens to be evaluated on. It does not select or build a kernel package. It
does not set a `sched_` sysctl or write to `/sys/kernel/debug/sched/features`. Every assertion this
module carries checks *stated* facts for *internal* consistency — does `microarch` even make sense
given `arch`, do `coreTypes`' two groups sum to the totals — never against ground truth this module
has no way to observe. Verifying a declaration against real hardware is a different job, for a
different module, that reads `config.nixcpu.*` the same defensive way this whole nix* family reads
across repo boundaries.

The package layer is separate by design. `nixosModules.packages` and
`systemManagerModules.packages` consume a declared `nixcpu.capabilities` set, whose entries all
default off:

- `microcode` selects exactly one Intel or AMD early-boot blob for bare-metal x86. NixOS realizes
  it through `hardware.cpu.<vendor>.updateMicrocode`; the system-manager backend hands the native
  package to nixarch, so mkinitcpio can embed it in the boot artifact.
- `telemetry` selects `turbostat`, an observational tool. It changes no CPU policy.
- `msr` selects `msr-tools` only after the host explicitly declares a usable MSR interface. It
  never loads that interface or runs its write-capable command.

This is deliberately not a generic VM toolset. A virtual machine's hypervisor owns microcode and
physical power policy; a container shares the outer kernel. Provider allocation facts such as
vCPUs, sustained fractions, credits, and CPU-platform guarantees stay in nixvps rather than being
misrepresented as physical CPU topology here.

## The one assertion that has to force two fields a plain `||` would rather skip

`microarch`'s consistency check against `arch` is a boolean `||`: `cfg.arch == "x86_64" ||
cfg.microarch == null`. Nix's `||` evaluates its left operand first and skips the right one
entirely once the left is `true` (short-circuit, left-to-right, never the reverse) — which means
that expression, written plainly, only forces `cfg.arch` at all once something evaluates it, and
only forces `cfg.microarch` when `arch` turns out to be `"aarch64"` (the one case the left disjunct
is `false`). On the common, *valid* path — an x86_64 host with a real microarch level set — the
left disjunct is `true` and the right one is never touched. Measured the hard way, against this
exact module: an x86_64 host declaring `nixcpu.microarch = "x86_64-v5"` (not one of the four levels
`lib.catalogue.microarchLevels` actually defines) built successfully, because `cfg.microarch` —
and therefore the `types.enum` check that should have rejected it — was never forced in the first
place. `modules/nixcpu.nix` wraps the whole comparison in two nested `builtins.seq` calls,
`builtins.seq cfg.arch (builtins.seq cfg.microarch (...))`, which force both fields to weak head
normal form *unconditionally*, before the short-circuiting `||` ever gets a chance to skip either
one. See that assertion's own comment for the same explanation in place, and
`checks/default.nix`'s `arch/unset-fails-the-build` and
`microarch/unknown-level-fails-by-type-before-any-assertion-runs` tests for the proof, in both
directions.

## `nixhost`, and where this fits

`nixhost` is the umbrella namespace design this repo's own `arch`/`microarch`/`cores`/`threads`/
`scheduler` fields are shaped to slot into directly as its Level-1 `resources.cpu` fact — the same
relationship `nixstorage.disks` and `nixiam.posix` each have to their own
corner of that design. `nixcpu` has no dependency on `nixhost` or any other nix* repo: it is a leaf
domain, read defensively by whatever composes it, never the other way around.
