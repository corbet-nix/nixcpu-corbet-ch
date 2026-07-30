# studies

Written-up findings: things that were tried in [`../experiments/`](../experiments/README.md),
worked (or failed instructively), and are worth recording properly — with the reasoning, not just
the result.

A study earns its place here once it changed a decision in the main project. Nothing has closed
yet. `nix flake check` proves `modules/nixcpu.nix`'s option surface and assertions, and
`lib/catalogue.nix`'s own facts, behave as documented against small, hand-written fixtures and the
three shipped examples — including both directions of every assertion (arch/microarch consistency,
the threads-vs-cores floor, and both `coreTypes` sum checks). It does not prove any of
[`../experiments/README.md`](../experiments/README.md)'s open questions: whether
`darwinModules.nixcpu` actually composes into a real nix-darwin configuration, whether this
catalogue's `requiredFeatures` spelling matches a real `/proc/cpuinfo` verbatim, or whether the
two-group `coreTypes` shape holds up against a genuine 3-cluster hybrid design.

Nothing invented below — this is a list of what would be worth writing up if one of those
experiments closes, not a result:

- **`darwinModules.nixcpu` proven against a real nix-darwin eval** (experiment 001) — once a
  `nix-darwin` input and a composed `darwinConfiguration` exist in `checks/`, the finding (parity
  confirmed, or a genuine incompatibility found and fixed) belongs here.
- **Catalogue flag spellings verified against a real `/proc/cpuinfo`** (experiment 002) — once
  `microarch` has an actual verifier reading real hardware, whether this repo's `requiredFeatures`
  strings needed correcting to match the kernel's own spelling.
- **Whether two `coreTypes` groups is enough** (experiment 003) — once a genuine 3-cluster hybrid
  host needs declaring, whether the two-group shape actually pinched, or folding a low-power
  cluster into `efficiency` turned out to be the right call after all.

None of these have been run. Until one is, this directory stays empty of findings by design — see
`../experiments/README.md` for the reasoning behind each open question in the meantime.
