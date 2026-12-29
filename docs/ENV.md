# Environment variables

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file owns the environment variables the engine reads. Configuration-file
options are owned by `docs/CONFIGURATION.md`; `${env:NAME}` placeholder
resolution for secret values is described there and is not repeated here.

## Definitions used in this file

- **Engine resolution** — the runtime root the `devkit` command loads the
  engine module from for this invocation.
- **Override** — a variable that changes a default only while it is set.

## Specification

| Variable | Read by | Meaning | Default when unset |
|---|---|---|---|
| `DEVKIT_RUNTIME_ROOT` | engine resolution | Root directory of the runtime to use; takes precedence over the installed ROMS runtime location | The installed runtime at `C:\roms\devkit` (evidence: `docs/CONFIGURATION.md:111`, `CHANGELOG.md`) |

### Precedence

`DEVKIT_RUNTIME_ROOT`, when set to an existing directory, wins over the
installed runtime path. The test suite sets it to point at an extracted
package instead of the installed engine (evidence: `tests/README.md`, which
documents the suite running the extracted runtime).

### Validation

The variable must name an existing directory that contains the engine payload.
An invalid value surfaces as a resolution error from the entry point with the
command's normal exit-code behaviour (evidence: `docs/COMMANDS.md` exit-code
table).

## Algorithms

None. The variable is a single override read at start-up.

## Examples

```powershell
$env:DEVKIT_RUNTIME_ROOT = 'C:\roms\devkit'
devkit version
```

Running this on a machine with an installed runtime prints the installed
engine's version; pointing the variable at an extracted package directory
instead runs that extracted copy (evidence: `tests/Test-DevKitCore.ps1`
runtime selection).

## Forbidden

- Treating any other variable as engine configuration; all other settings live
  in `devkit.json` (evidence: `docs/CONFIGURATION.md`).
- Storing secret values in environment variables owned by the engine; secrets
  are referenced by name and resolved through config placeholders
  (evidence: `docs/PRIVATE-DATA.md`).

## Extension points

None. A second variable would require a matching suite check and a row here.

## Open items

None pending.
