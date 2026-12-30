# Glossary

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file owns the vocabulary of DevKit. Every term that appears in two or more
documents is defined here once, with the evidence that backs it. Other
documents use these terms with exactly these meanings and link here instead of
redefining them. Evidence paths point into this repository; runtime paths such
as `.devkit/...` exist inside a generated project workspace, not in this
repository.

## Definitions used in this file

- **Term** — a name with one meaning in all DevKit documents.
- **Is NOT** — a contrast that prevents the most likely confusion.
- **Avoid** — synonyms that other documents must not use for the term.
- **Related** — documents or source paths where the term is used or implemented.

## Specification

### Engine and packaging

| Term | Definition | Is NOT | Avoid | Related |
|---|---|---|---|---|
| devkit-core | This engine repository: source, templates, tests and docs for the universal project-local DevKit. It is an authoring checkout, not a runtime. | The installed `devkit` runtime package |  | README.md |
| RMS package | The distributable `devkit-<version>.rms` archive built by `src/Core/Build-Package.ps1` from the payload plus `runtime.json` and `roms_package.json`. | This repository; a project workspace |  | src/Core/Build-Package.ps1, CHANGELOG.md |
| ROMS runtime | The installed engine that the `devkit` command resolves to, by default under `C:\roms\devkit` with a shim under `C:\roms\bin`. | A core checkout; a portable engine |  | README.md, src/DevKit.psd1 |
| Core checkout role | A checkout of this repository. Role detection makes runtime commands refused here; only core build scripts and tests run. | A runtime; a portable engine |  | README.md, docs/ARCHITECTURE.md |
| Runtime role | An extracted or installed engine copy that executes `init`, `setup`, `validate` and the other project commands. | This repository |  | docs/ARCHITECTURE.md |
| SemVer prerelease | Version identifiers such as `0.4.0-alpha.1` compared by SemVer 2.0.0 precedence in `devkit update`: numeric identifiers numerically, others lexically, a release newer than its prereleases, build metadata ignored. | A date-based or free-form version |  | src/Lib/Runtime.ps1, CHANGELOG.md |

### Project model

| Term | Definition | Is NOT | Avoid | Related |
|---|---|---|---|---|
| `.devkit` workspace | The project-local store: one standalone Git repository per project root holding config, private data, generated context, skills and state. No central registry exists. | The product repository; the engine installation |  | README.md, docs/ARCHITECTURE.md |
| Schema 2 config | The `devkit.json` configuration shape: `engine.mode` is `system` or `portable`, `engine.version` is recorded at `init` or `update`. Schema 1 is rejected. | Schema 3 (the private manifest schema) |  | docs/CONFIGURATION.md |
| System engine | The default engine mode: commands execute from the installed ROMS runtime or `DEVKIT_RUNTIME_ROOT` when set. | The portable engine |  | docs/CONFIGURATION.md |
| Portable engine | An opt-in mode that copies the runtime payload into `.devkit/engine`; it serves only its owner project or a subdirectory of it. | The system engine; a vendored copy in product Git |  | docs/CONFIGURATION.md, CHANGELOG.md |
| Workspace shapes | The supported project layouts: plain folder, independent Git repository, mixed workspace, and Git superproject with one shared `.devkit` store per root. | Remotes, branches or submodule layout choices |  | README.md, docs/ARCHITECTURE.md |
| Live link | A link that keeps an external file or folder at its original path: a file link for a file, one entry-folder junction for a directory. | A copy; a moved file |  | README.md, src/Lib/Links.ps1 |

### Inventory and private data

| Term | Definition | Is NOT | Avoid | Related |
|---|---|---|---|---|
| Private-data inventory | The unified file and link inventory at `.devkit/private/manifest.json` (schema 3) with `entries` (collected lifecycle) and `inventory` (live state) collections. | The product repository index; a file listing |  | docs/INVENTORY.md, src/Lib/Inventory.ps1 |
| Tracking class | The recorded Git intent and state of an inventory record: `devkit-tracked`, `devkit-ignored`, `product-excluded`, `product-tracked-violation`, `external-link`, `unclassified`. | The management class |  | docs/INVENTORY.md |
| Management class | What a record is in the workspace: source, generated, collected, local overlay, tracked tool template, runtime artifact, backup, mount, report or temporary data. | The tracking class |  | docs/INVENTORY.md, src/Lib/Inventory.ps1 |
| Development-private name | A complete file name (case-insensitive) that classifies as a development document by default, such as `_PLAN.md`, plus `.private.md` and `.local.md` suffixes; paths under `plan/` or `plans/` classify as development plans. | Everything under a `docs/` folder; public docs |  | src/Lib/Inventory.ps1, docs/INVENTORY.md |
| Secret reference | An environment-variable name recorded so a value can be resolved at use time. Values are never stored, logged or copied. | A stored secret; a placeholder value |  | docs/CONFIGURATION.md, src/Lib/PrivateData.ps1 |
| Collect | The approved `devkit private` action that moves a source into `.devkit/private`, hashes it, and links the original path back. | Registration, which classifies without collecting |  | src/Lib/PrivateData.ps1, docs/INVENTORY.md |

### Git gateway

| Term | Definition | Is NOT | Avoid | Related |
|---|---|---|---|---|
| Scoped Git gateway | The only path for `.devkit` Git operations, wrapped by `devkit-git.ps1` and routed through policy with `manual`, `ask` and `auto` modes. It never operates on a product repository. | Plain `git` in the workspace; product Git tooling |  | README.md, docs/ARCHITECTURE.md |
| Private commit | A commit in the `.devkit` repository, always a separate approved operation after review; `inventory scan` never stages or commits. | An automatic commit; a product commit |  | docs/INVENTORY.md |
| Product exclude | A local `.git/info/exclude` rule that keeps a path out of product Git without touching the tracked `.gitignore`. | A tracked ignore rule; an untrack of committed files |  | docs/INVENTORY.md, src/Lib/GitExclude.ps1 |
| Workspace sync status | Read-only reporting of differences between live and recorded workspace state, with results such as `missing`, `hash-drift`, `link-drift`, `class-drift` and `unclassified`. | A synchronization job; a background process |  | docs/INVENTORY.md |

### Agents, skills and reports

| Term | Definition | Is NOT | Avoid | Related |
|---|---|---|---|---|
| Always-loaded context | The lean agent prompt every session carries; universal rules in `templates/AGENTS.core.md` plus a router. Procedures stay in generated task context loaded on demand. | The full task-context corpus; conversation memory |  | templates/AGENTS.core.md, docs/ARCHITECTURE.md |
| Generated task context | Per-agent topic procedures generated into `.devkit/generated/agents/` from templates, routed from the agent definition. | Always-loaded context; product docs |  | docs/ARCHITECTURE.md |
| project-devkit agent | The generated default agent that owns only the `.devkit` repository and routes tasks to its generated context. | Product coding agents; this repository's maintainer agent |  | templates/agents/project-devkit/AGENT.md |
| Skill lock | `skills/lock.json`, recording catalogued skills installed from Git into `.devkit/skills` at a pinned full commit SHA or a resolved stable release tag. | A floating branch checkout; a skill cache |  | templates/skills/catalog.json, docs/COMMANDS.md |
| Sanitized report | A local issue report free of project paths, names, URLs, secrets and file contents; posted to the default issue tracker only with `-Approve` when `gh` is available. | A log file; a debug bundle |  | docs/COMMANDS.md |

## Algorithms

None. This file defines vocabulary only; classification and command behaviour
are specified in the documents linked from each term.

## Examples

`engine mode` resolves as follows in every document: read `engine.mode` from
schema 2 config (`system` or `portable`); `system` means the command runs from
the ROMS runtime or `DEVKIT_RUNTIME_ROOT`; `portable` means it runs from
`.devkit/engine` and stays inside the owner project. A document that said
"global" or "vendored" engine would be wrong; those words are retired
(evidence: `docs/CONFIGURATION.md`, `CHANGELOG.md`).

## Forbidden

- Two names for one thing: each concept has exactly one term here.
- Defining a term with itself instead of with its meaning and evidence.
- Retired words in documents: `global` or `vendored` engine modes, and the
  removed home-directory environment names (the test suite rejects them;
  evidence: `tests/cases/09-static.ps1`).
- Storing or implying secret values anywhere in documentation.

## Extension points

None. New vocabulary is added here, in the tables above, with evidence; other
documents link to a term instead of defining a private variant.

## Open items

None pending. Terms are added when a document introduces a concept used in
more than one place.
