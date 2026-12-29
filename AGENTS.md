# Agent rules for this repository

> Type: How-to | Status: Implemented | Verified against: 85e04d8

## Goal and when to use this

Give any AI coding agent the minimum it needs to work safely in
`devkit-core`. This file is always-loaded context: it routes, it does not
teach. Detailed procedures live in the documents linked below.

## Prerequisites

- Know the role of your checkout: this is the engine's authoring repository
  (a core checkout). Runtime commands are refused here (evidence:
  `README.md`, `docs/ARCHITECTURE.md` Roles).
- The full agent definition with permissions and the task router is
  `.opencode/agents/core-maintainer.md`; this file never overrides it.

## Steps

1. Reproduce any reported problem in a disposable fixture under the system
   temporary directory; never against a live project (evidence: repository
   conventions, `tests/README.md`).
2. Fix the smallest layer that owns the behaviour: policy, gateway, config,
   generator, command or template (evidence: `docs/ARCHITECTURE.md`).
3. Run the suite that matches the change while iterating and the full suite
   before presenting (procedure: `docs/TESTING.md`).
4. Update `CHANGELOG.md` and the affected documents with every behaviour
   change (repository convention).
5. Keep engine changes universal: no product-specific names, paths or
   contracts in `src/`, `templates/` or `tests/` (evidence: `README.md`).

## Verify it worked

The full suite prints `PASSED: <n> checks.`; the change is presented as diff +
failing test + fix + results, uncommitted, for the developer to decide
(evidence: `docs/DEVELOPMENT.md`).

## Troubleshooting

- Safety invariants (no secret storage, no dataset copying, no execution of
  uploaded content, approval-gated destructive or remote operations) are not
  negotiable; see `docs/SECURITY.md`.
- Documentation names are pinned by the Static suite; update content in
  place, never rename documents.

## Document map

Vocabulary: `docs/GLOSSARY.md` · Requirements: `docs/PROJECT_SPEC.md` ·
Design: `docs/ARCHITECTURE.md` · Layout: `docs/STRUCTURE.md` · Commands:
`docs/API_SPEC.md` and `docs/COMMANDS.md` · Config: `docs/CONFIGURATION.md` ·
Env: `docs/ENV.md` · Data shapes: `docs/DATA_CONTRACTS.md` · Errors:
`docs/ERRORS_AND_RECOVERY.md` · Security: `docs/SECURITY.md` · Privacy:
`docs/PRIVACY.md` · Private data guide: `docs/PRIVATE-DATA.md` · Inventory:
`docs/INVENTORY.md` · Testing: `docs/TESTING.md` · Development:
`docs/DEVELOPMENT.md` · Tutorial: `docs/GETTING_STARTED.md` · Index:
`docs/00_DOCS_INDEX.md`
