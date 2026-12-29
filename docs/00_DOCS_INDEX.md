# Documentation index

> Type: Reference | Status: Implemented | Verified against: 85e04d8

## Purpose and scope

This file lists every document in the documentation set, its type and its
one-line purpose, with a reading order and a question lookup. It lists only
documents that exist; private documents need a separate private index
(convention: `docs/INVENTORY.md`).

## Definitions used in this file

- **Type** — Tutorial (learn by doing), How-to (finish a task), Reference
  (look up exactly), Explanation (understand why).
- **Owner** — the single file responsible for a fact; other files link or
  copy it inside markers.

## Specification

| Document | Type | Purpose |
|---|---|---|
| [Glossary](GLOSSARY.md) | Reference | Vocabulary shared across the documents, with evidence |
| [Project specification](PROJECT_SPEC.md) | Explanation | Goals, requirements, non-goals, success criteria |
| [Architecture](ARCHITECTURE.md) | Explanation | Roles, package, runtime flow, gateway, state, safety |
| [Structure](STRUCTURE.md) | Reference | Source tree, dependency direction, naming |
| [Data contracts](DATA_CONTRACTS.md) | Reference | Config, package and inventory manifest shapes |
| [Command reference](API_SPEC.md) | Reference | Command surface, actions, exit codes |
| [Commands](COMMANDS.md) | Reference | Full option tables and command behaviour |
| [Configuration](CONFIGURATION.md) | Reference | Schema 2 fields, placeholders, validation |
| [Environment variables](ENV.md) | Reference | Variables the engine reads |
| [Errors and recovery](ERRORS_AND_RECOVERY.md) | Reference | Error categories, exit codes, recovery guarantees |
| [Security](SECURITY.md) | Reference | Controls, gates and guarantees |
| [Privacy](PRIVACY.md) | Reference | Collected vs never-collected, retention, deletion |
| [Inventory](INVENTORY.md) | Reference | Unified inventory, classification, scan/status/verify |
| [Private data](PRIVATE-DATA.md) | Reference | Private docs, datasets, secrets, collect/prune/restore |
| [Testing how-to](TESTING.md) | How-to | Run and extend the test suite |
| [Development how-to](DEVELOPMENT.md) | How-to | Build, extend and document the engine |
| [Getting started tutorial](GETTING_STARTED.md) | Tutorial | First validated project, step by step |
| [Troubleshooting](TROUBLESHOOTING.md) | How-to | Common failures and recovery |
| [Agent rules](../AGENTS.md) | How-to | Always-loaded rules for agents in this repository |
| [Docs index](README.md) | Reference | The curated docs folder index with audiences |

## Algorithms

None. This file is a directory, not a procedure.

## Examples

Question to file: "What does `engine.mode: portable` mean?" →
[Configuration](CONFIGURATION.md) and [Glossary](GLOSSARY.md). "Why did my
report not post?" → [Security](SECURITY.md) controls and
[Troubleshooting](TROUBLESHOOTING.md). "Which suite do I run?" →
[Testing how-to](TESTING.md) and `tests/README.md`.

## Forbidden

- Listing a document that does not exist.
- Two documents owning the same fact; the copy sits inside markers.
- Publishing private documents in this public index.

## Extension points

New documents take one row here, a type, and an owner statement; the curated
folder index in [README.md](README.md) keeps its audience table.

## Open items

None pending.
