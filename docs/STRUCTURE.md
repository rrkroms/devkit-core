# Repository structure

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file owns the source tree, the dependency direction between layers and
the naming conventions of this repository. Component behaviour lives in
`docs/ARCHITECTURE.md`; the user-visible command surface lives in
`docs/COMMANDS.md`.

## Definitions used in this file

- **Layer** — a directory whose files may depend only on layers listed as
  allowed in the dependency table below.
- **Payload** — the files `src/Core/Build-Package.ps1` packages into
  `build/devkit-<version>.rms` (evidence: `src/Core/README.md`).

## Specification

### Source tree

```text
devkit-core/
├── devkit.ps1          # CLI entry point (payload)
├── devkit-git.ps1      # scoped Git gateway wrapper (payload)
├── src/
│   ├── DevKit.psd1     # module manifest, version and prerelease metadata
│   ├── DevKit.psm1     # module loader
│   ├── Commands/       # one file per CLI command (payload)
│   ├── Lib/            # engine libraries: Config, Inventory, Sync*, ... (payload)
│   └── Core/           # build and packaging tooling; never packaged
├── templates/          # scaffold, agents, task context, tool config, skill catalog
├── examples/           # one config.json per supported project shape
├── docs/               # user documentation (this folder)
├── tests/              # suite runner, cases, README suite table
└── build/              # generated .rms packages (git-ignored)
```

(evidence: repository listing and the layout tree in `README.md`)

### Dependency direction

| From | May depend on | Must not depend on |
|---|---|---|
| `src/Commands/*` | `src/Lib/*` | `src/Core/*`, templates content |
| `src/Lib/*` | other `src/Lib/*` files | `src/Commands/*`, `src/Core/*` |
| `src/Core/*` | `src/Lib/*` (packaging) | runtime commands (build tooling only) |
| `devkit.ps1` | `src/DevKit.psm1` | — |
| `tests/*` | `src/*`, `templates/*` | nothing in `build/` |

Rules: `src/Core` is authoring tooling and is excluded from the package
payload; engine code contains no product-specific names or paths; templates
never embed command procedures that belong in generated task context
(evidence: `src/Core/README.md`, `README.md`, `docs/ARCHITECTURE.md`).

### Naming conventions

- Commands: `Get-DevKit<Thing>.ps1` / `Invoke-DevKit<Thing>.ps1` in
  `src/Commands` (evidence: `src/Commands` listing).
- Libraries: one domain per file in `src/Lib` (`Config.ps1`, `Inventory.ps1`,
  `Sync*.ps1`, ...); functions prefixed `Get-`, `Test-`, `New-`, `Assert-` or
  `Invoke-` with `DevKit` in the noun.
- Tests: numbered case files `tests/cases/NN-<area>.ps1` (evidence:
  `tests/cases` listing).
- Documents: UPPER-SNAKE names in `docs/`; hyphenated historical names such as
  the getting-started guide and the private-data guide are kept (never
  renamed; evidence: `tests/cases/09-static.ps1` index assertions).

## Algorithms

None. This file describes static layout only.

## Examples

Adding a new command: create `src/Commands/Invoke-DevKit<Thing>.ps1`
(depending only on `src/Lib`), register it in the CLI help and loader, add a
case file under the matching suite, and run the suite named for that area in
`tests/README.md` before `All`.

## Forbidden

- `src/Commands` importing `src/Core`.
- Product names, paths or contracts anywhere under `src/` or `templates/`.
- New files at the repository root; only the entry points and metadata files
  listed above live there (evidence: root listing in `README.md`).
- Packaging `src/Core` into the `.rms` payload.

## Extension points

- New libraries: add one `src/Lib/<Domain>.ps1` file and dot-source it from
  `src/DevKit.psm1` (evidence: `src/DevKit.psm1`).
- New templates: register entries in `templates/skills/catalog.json` or the
  tool registry under `templates/` (evidence: `docs/ARCHITECTURE.md`
  Extensibility).

## Open items

None pending.
