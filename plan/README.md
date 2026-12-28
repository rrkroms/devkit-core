# Plans

Approved work for devkit-core, kept as durable context so a lost or compacted
session can resume without the conversation.

DevKit is alpha and has no release target. `VERSION` and any tag are set only by
the owner; plans and agents never choose a version or bump.

| Plan | Status | Release | Summary |
|---|---|---|---|
| [001 - Commit-message skill](001-commit-message-skill.md) | Superseded in part by 002 | owner-set | Commit standard and agent surfaces. No CLI, no gateway change. |
| [002 - Commit-message via project-docs-manager](002-commit-message-via-project-docs-manager.md) | Approved; F1-F8 fixes complete, pending push; phase 5 superseded by 003, phases 6-8 adopted there | owner-set | On-demand extension machine: `project-docs-manager` holds only `extensions/index.json` + `installed.json`; content lives in repo-root `skill-extensions/` and is fetched at a pinned commit SHA; lock hashes are LF-normalized for drift only; autonomous mode runs Create+Update. |
| [003 - Runtime package and project isolation](003-runtime-package-and-project-isolation.md) | Approved for the runtime/package model; DevKit agent surfaces under discussion | owner-set | One `devkit` RMS package installed by `roms`; `system` default, `portable` opt-in; one payload enumerator and generated `runtime.json`; schema-based compatibility; pinned skills from Git; private data move+link with entry-folder junctions; default report submission to devkit-core; G1-G13 register and phase order. |
| [004 - Agent context structural phase](004-agent-context-structural-phase.md) | Approved structure; corrected after tool-discovery, plan-merge and safety reviews; complete, including final package/runtime verification | owner-set | Canonical `agents/<agent>/` folders with per-tool definition variants, shared skills, registry-driven `tools/` layout, generated `.devkit/generated/tools.json`, root dot-folder links, and staged migration of existing tool folders to local-only profile overlays. |
| [005 - Private development continuity and tool configuration sharing](005-private-development-continuity-and-tool-sharing.md) | Purpose, full context, dual-mode workspace-state design, complete private-data inventory and development-document template approved in principle; seven docs-manager outputs approved private by default; submodule and detailed protocol questions remain; not started | owner-set | Preserve the independent product/private DevKit boundary while defining product/DevKit lifecycle coordination and optional tracked tool-configuration templates with local-only overlays. Includes the complete Plan 004 baseline and new-session handoff. |

Add the next plan as 006-<slug>.md and a row here.

## Execution protocol (approved 2026-12-08)

- Implement one phase at a time, in plan order.
- After each phase: run the affected checks, commit the phase with the standard evidence, and report the commit before starting the next phase.
- Never implement the whole plan in a single commit.
- Every commit message follows the standard in plan 002: subject, body, and mandatory `Tests:` and `Verification:` evidence.
- A phase that changes `devkit-core` runs `pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1` before its commit.

### Phase and commit boundaries

| Phase | Repository | Scope | Commit subject |
|---|---|---|---|
| 1 | `agent-skills` | Rename folder, frontmatter, headings, script output and single-file edition | `refactor(skill): rename to project-docs-manager` — `7ca050a` |
| 2 | `agent-skills` | Extension library infrastructure only: `extensions/index.json` schema, `extensions/installed.json`, loading rules in `SKILL.md`/`README.md`; no extension content | `feat(skill): add extension library infrastructure` — `bdde071` |
| 3a | `agent-skills` | Commit-messages content only: `extensions/commit-messages/EXTENSION.md` | `feat(skill): add commit-messages extension content` — `cad34d2` |
| 3b | `agent-skills` | Registration: catalog entry pinned to `cad34d2`, pointers in `SKILL.md`/`README.md` | `feat(skill): register commit-messages extension` — `72c7d1e` |
| 4 | `agent-skills` | Autonomous mode: `references/modes.md`, the modes table row, `README.md`; installed copy synced and hash-verified | `feat(skill): add opt-in autonomous mode` — `7658e81` |
| 4b | `agent-skills` | History split: docs branch rebuilt on `master`, recommender moved to its own branch, catalog ref re-pinned | `fix(skill): repoint extension catalog to split history` — `593ddf8` |
| 4c | `agent-skills` | F1-F8 review fixes: content moved to `skill-extensions/`, commit pin + LF-normalized lock hashes, autonomous Create+Update, README alignment, byte-stable build, `.pytest_cache` skip | `df23833`, `3179650`, `9bb1340`, `2c8fdcf`, `0aa880d`, `4091642`, `30d4eeb`, `cb442a2` |
| 5 | `devkit-core` | Ship the skill template under `templates/skills/project-docs-manager/` + template tests | `feat(skills): add project-docs-manager skill template` |
| 6 | `devkit-core` | Link project skills into OpenClaude and extend `validate` + tests | `fix(generator): link project skills into OpenClaude` |
| 7 | `devkit-core` | Agent surfaces: `AGENTS.core.md`, project-coder, project-devkit, core-maintainer and OpenClaude copies + tests | `feat(agents): require commit evidence in commit messages` |
| 8 | `devkit-core` | Docs, CHANGELOG, final test run; no version bump | `docs: document the commit-message extension` |

Each commit regenerates the single-file edition when `SKILL.md` or `references/` changes. The
commit-messages extension is never bundled with the extension-library infrastructure commit.

Branches: both skill branches are merged into `master` (`3f75636`): `bc973c9` merges
`project-docs-manager` (`593ddf8`) and `3f75636` merges `project-aware-model-recommender`
(`a1cb631`). The prompt move is `ac07ae7`. The old mixed branch is archived as
`archive/project-docs-generator-mixed` at `ca1a6d3`. Remote heads: `master` `3f75636`,
`project-docs-manager` `593ddf8`, recommender `a1cb631`, archive `ca1a6d3`. The F1-F8 fixes
are local to `project-docs-manager` until the user pushes; do not push unprompted.

Status: skill phases 1-4 and the F1-F8 fixes are complete on `project-docs-manager`; the
fixes are not merged. The installed copy matches the fixed skill source and carries no
extension content. `devkit-core` phases 5-8 are not started.

