# Data contracts

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file owns the serialized shapes the engine reads and writes: the
configuration file, the package manifests and the private-data inventory
manifest. Field semantics and validation behaviour live in
`docs/CONFIGURATION.md`; inventory classification lives in `docs/INVENTORY.md`.

## Definitions used in this file

- **Schema 2** — the current `devkit.json` configuration shape.
- **Manifest** — a JSON document embedded in or written by the engine.

## Specification

### Configuration file — `.devkit/config.json` (schema 2)

| Field | Type | Nullable | Default | Constraint |
|---|---|---|---|---|
| `schemaVersion` | integer | no | `2` | Must be `2`; schema 1 is rejected without migration (evidence: `CHANGELOG.md`) |
| `projectId` | string | no | — | Matches `^[a-z0-9][a-z0-9-]*$` (evidence: `src/Lib/Config.ps1:69`) |
| `engine.mode` | string | no | `system` | `system` or `portable` (evidence: `CHANGELOG.md`) |
| `engine.version` | string | no | recorded at `init`/`update` | SemVer with optional prerelease identifier (evidence: `src/DevKit.psd1`, `docs/CONFIGURATION.md`) |

Placeholders in string values: `${env:NAME}` resolves an environment variable;
unset variables are errors (evidence: `docs/CONFIGURATION.md:421-424`).

### Package manifest — `roms_package.json` (inside the `.rms`)

| Field | Type | Example value |
|---|---|---|
| `name` | string | `devkit` |
| `version` | string | `0.4.0-alpha.1` |
| `author` | string | `Win2Droid` |
| `architecture` | string | `all` |
| `commandName` | string | `devkit` |
| `executable` | string | `devkit.cmd` |
| `priority` | integer | `100` |
| `dependencies.system` | array of strings | `git`, `powershell>=5.1` |
| `files` | array of strings | the payload file list |

(evidence: the manifest emitted by `src/Core/Build-Package.ps1`)

### Runtime manifest — `runtime.json`

Carries the engine version of the packaged payload next to
`roms_package.json` (evidence: `CHANGELOG.md` package description,
`docs/ARCHITECTURE.md` Package section).

### Inventory manifest — `.devkit/private/manifest.json` (schema 3)

Two collections (evidence: `docs/INVENTORY.md`, `src/Lib/Inventory.ps1`):

- `entries`: collected-data lifecycle records used by `private verify`,
  `prune` and `restore`.
- `inventory`: the unified file and link inventory.

Each inventory record carries: ID, project-relative path, `kind` (`file`,
`directory`, `file-link`, `directory-link`), class, management model, tracking
class, `scope` (`shared` or `machine`), optional link target, optional group,
SHA-256 when required, and size when applicable (evidence:
`docs/INVENTORY.md`, `src/Lib/Inventory.ps1:329-405`).

## Algorithms

None. Shapes only; validation algorithms are the command behaviours in
`docs/COMMANDS.md`.

## Examples

A minimal schema 2 configuration after `init` (values from `README.md` Quick
start and `docs/CONFIGURATION.md:23`):

```json
{
  "schemaVersion": 2,
  "projectId": "my-project",
  "engine": { "mode": "system", "version": "0.4.0-alpha.1" }
}
```

## Forbidden

- Two shapes for one artifact; each file above has exactly one owner section.
- Adding a field without a suite update (`Schema` suite enumerates payloads;
  evidence: `tests/README.md`).
- Storing secret values in any field; only names and placeholders are allowed
  (evidence: `docs/PRIVATE-DATA.md`).

## Extension points

New fields land with a `Schema` suite update and a row in the owning table;
`docs/CONFIGURATION.md` documents their validation behaviour.

## Open items

None pending.
