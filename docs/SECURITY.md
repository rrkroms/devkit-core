# Security controls

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file owns the security controls of the engine: what it refuses, what it
never stores, and how operations are gated. The privacy data lifecycle
(retention and deletion of private content) is owned by `docs/PRIVACY.md`;
the reasons behind these choices are discussed in `docs/ARCHITECTURE.md`
Safety boundaries.

## Definitions used in this file

- **Control** — a refusal, gate or guarantee enforced by the engine or its
  test suite.
- **Approval gate** — an explicit user flag or confirmation required before an
  operation mutates or publishes anything.

## Specification

| Control | Guarantee | Evidence |
|---|---|---|
| No secret storage | Only environment-variable names are recorded; values are resolved at use time through `${env:NAME}` placeholders and unset names are errors. | `docs/PRIVATE-DATA.md`, `docs/CONFIGURATION.md:456-467` |
| No project registry | The engine never stores a list of projects. | `README.md` Safety |
| Local excludes only | Private path rules go to `.git/info/exclude`, never a tracked `.gitignore`. | `README.md` Safety, `src/Lib/GitExclude.ps1` |
| Scoped gateway | Every `.devkit` Git operation flows through the gateway with `manual`/`ask`/`auto` policy; the product repository is never operated on through it. | `docs/ARCHITECTURE.md` Git gateway, `Git` suite |
| Remote-operation limits | Remote actions use only explicitly named configured remotes, show redacted URLs, never store credentials and never force-push; `rebase` requires `-ConfirmHistoryRewrite` and stays under backup refs. | `README.md` Safety, `Sync` suite |
| No uploaded-content execution | The engine never executes uploaded content or project binaries. | `README.md` Safety |
| Sanitized reports | Reports contain no project paths, names, URLs, secrets or file contents; network posting requires `-Approve` with the default target and available `gh`. | `README.md` Safety, `Reports` suite |
| Tracked-path protection | Tracked paths are not silently replaced; existing paths are backed up under `.devkit/backups/` before `-Force` replacement. | `README.md` Safety |
| Approval-gated mutations | Destructive, remote, credential and submodule operations require explicit approval; recommendations are never mutations. | `docs/INVENTORY.md`, `docs/COMMANDS.md` |

### Authentication

The engine holds no credentials. Remote Git authentication uses the user's
configured Git credentials, and report posting uses the user's existing `gh`
authentication (evidence: `README.md` report paragraph). The engine never
reads or stores token files.

### Network exposure

The only network operations are user-directed Git remotes and, with
`-Approve`, an issue post to the packaged default target. An overridden report
target stays prepare-only (evidence: `README.md` report paragraph). No
service listens on any port; there is no scheduler or daemon (evidence:
`README.md` Safety, non-goals in `docs/PROJECT_SPEC.md`).

## Algorithms

None. Enforcement is policy code in the gateway and command layer
(`src/Lib/ProjectGit.ps1`, `src/Lib/Sync*.ps1`).

## Examples

Running `devkit report` without `-Approve` writes the sanitized `.issue.md`
body and prints the manual-submission URL; no network call is made. Adding
`-SendTarget remote -Approve` posts only when the target is still the packaged
default, `gh` is installed and authenticated, and sanitization passes — any
other condition leaves the local body and prints the URL (evidence:
`README.md` report paragraph).

## Forbidden

- Storing, logging or copying secret values anywhere, including fixtures.
- Widening a gateway denial without an explicit policy decision and a pinning
  test (evidence: `docs/ARCHITECTURE.md` Extensibility).
- Unattended or scheduled execution of any engine command.

## Extension points

None by default. Capability changes go through the gateway policy with a
pinning test (evidence: `docs/ARCHITECTURE.md`).

## Open items

None pending.
