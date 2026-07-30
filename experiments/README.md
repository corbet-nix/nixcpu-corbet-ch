# Experiments

Throwaway trials: spikes, one-off scripts, measurements not yet worth writing up properly. Nothing
here is guaranteed to work, be maintained, or survive the next cleanup pass. If something in here
turns out to matter, distill the actual finding into [`../studies/`](../studies/README.md) and let
the experiment stay disposable (or delete it).

This is also the open-questions ledger for nixcpu's own judgment calls — every entry below
corresponds to a claim reasoned in a module or README comment but not actually measured or
exercised by `checks/`. `nix flake check` proves the option surface and its assertions *evaluate*
correctly against small, hand-written fixtures (see `checks/default.nix`); none of it has been run
against a real, booted machine.

All open.

## 001 — is `darwinModules.nixcpu` actually usable, or just a plausible-looking alias?

**Question:** `flake.nix` exposes `darwinModules.nixcpu` pointing at the same
`modules/nixcpu.nix` file used for `nixosModules`/`systemManagerModules`, on the reasoning that the
module only uses bare `options`/`config.assertions` primitives common to every module system built
on `lib.evalModules`. This repo pulls in no `nix-darwin` input and has no check that actually
composes the module into a `darwinConfiguration` the way `checks/default.nix` does for the other
two backends — the alias is a reasoned guess, not a proven one, the same gap a sibling pure-data
repo's own experiment 001 flags for its identically-shaped alias.

**Hypothesis:** nix-darwin's module system is close enough to NixOS's own (both are
`lib.evalModules` underneath) that a module this simple — no `pkgs`, no `systemd`, no
platform-specific option namespace referenced — composes without incident.

**Method sketch:** add `nix-darwin` as a `checks`-only input, build a minimal `darwinConfiguration`
composing `darwinModules.nixcpu` with a small fixture (the `aarch64-host` example is the natural
candidate — an Apple Silicon Mac is exactly the machine this alias exists for), and add it to the
backend-parity checks alongside the existing NixOS/system-manager pair. This becomes concrete, not
speculative, the day an actual Mac host is wired to a `darwinConfiguration` that imports
this module.

**Status:** open.

## 002 — `microarch` is never checked against the CPU actually running

**Question:** this module's whole motivating claim is that a kernel built for a microarch level
the CPU doesn't have fails catastrophically at boot — but `nixcpu` itself never reads
`/proc/cpuinfo` or any other source of ground truth (see `modules/nixcpu.nix`'s own "what this repo
does not do" section for why that boundary is deliberate). Nothing today closes the loop between
"this is declared as `x86_64-v3`" and "this CPU's real flags actually satisfy `lib.catalogue.microarchLevels."x86_64-v3".requiredFeatures`".

**Hypothesis:** that verification belongs in a separate, small tool or module — a boot-time
assertion service, or a host-audit script that greps `/proc/cpuinfo`'s `flags` line against the
catalogue — that reads `config.nixcpu.microarch` defensively, the same way every consumer of a
nix* domain repo reads its sibling. It should not live in this repo, because the moment it does,
this module stops being pure data (see its own header, reason 2).

**Hypothesis untested:** whether `/proc/cpuinfo`'s exact flag spelling matches this catalogue's own
`requiredFeatures` strings on real, current kernels — they are believed to (this is the standard
Linux kernel spelling, cross-checked against the x86-64 psABI supplement's own flag table at time
of writing), but "believed to" is not "measured against a real `/proc/cpuinfo`".

**Method sketch:** on a real host, `grep flags /proc/cpuinfo | head -1 | tr ' ' '\n' | sort -u`,
diff against `lib.catalogue.microarchLevels."x86_64-v3".requiredFeatures`, and confirm every
required flag is actually present in the kernel's own spelling before building any automation on
top of the assumption that they match verbatim.

**Status:** open.

## 003 — `coreTypes` has only ever been checked against two hand-written fixtures

**Question:** `checks/default.nix`'s hybrid fixture uses a clean 4+4 performance/efficiency split.
Real hybrid Intel designs are rarely that even — some ship 3 distinct groups in practice (a low-power
"LP-E" cluster alongside the ordinary P/E split on some Meteor Lake / Lunar Lake SKUs) that this
module's two-group `coreTypes.performance`/`coreTypes.efficiency` shape has no way to express at
all.

**Hypothesis:** two groups covers the common case well enough to ship, and a third group (if this
ever needs one) is a straightforward `coreTypes.lowPower` addition later — a breaking change, which
this young, low-adoption repo can make freely (see the repo's own house convention on that). Not
worth generalizing to an open `attrsOf` group shape before a real host actually needs a third
group.

**Method sketch:** if a genuine 3-cluster hybrid host ever needs declaring, try it against the
current two-group shape first and see whether the gap is actually felt in practice, or whether
folding the low-power cluster into `efficiency` (arguably accurate — it IS the efficiency-oriented
group, just a second flavour of it) is good enough.

**Status:** open.
