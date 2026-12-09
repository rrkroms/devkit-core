# Plan 002 - Commit-message feature as an on-demand extension of project-docs-manager

- Status: approved; F1-F8 fixes complete on branch, pending push
- Scope: devkit-core engine + the project-docs-manager skill repo (own remote)
- Related: 001 - Commit-message skill
- Target release: none; DevKit is alpha and the owner sets `VERSION` and tags.

## 1. What is being built

`project-docs-manager` is the **host skill**. The commit-message feature is an **optional
extension**, not pre-installed. Installing the skill copies only `project-docs-manager/`;
extension content lives in the repo-root `skill-extensions/<id>/`. When a user or agent needs
it, the host skill fetches the extension from the skill repo's own remote into its source
folder, records it in the lock, and loads it.

Correction recorded: `/commit-message` was an invented example and is **not** part of the
design. The entry point is the existing skill, `project-docs-manager`.

## 2. The machine (final, approved; revised after the F1-F8 review)

1. Host: `project-docs-manager` (skill id), loaded via the skill tool or its registered
   entry point.
2. Extension content lives outside the host skill folder, at `skill-extensions/<id>/` in the
   skill repo. Copying `project-docs-manager/` never copies it.
3. Catalog: `extensions/index.json` lists every available extension (id, description,
   version, source remote, folder `path` in that remote, pinned commit `ref`, files).
4. Lock/state: `extensions/installed.json` records installed extensions with the pinned
   commit, the version, and one SHA-256 hash per installed file.
5. On demand: the host skill checks `installed.json`; if the extension is absent, it offers
   to add it, fetches every listed file at the pinned commit from the skill repo remote,
   writes them into `extensions/<id>/`, records the lock entry, then loads its `EXTENSION.md`
   when relevant. The commit SHA is the pin and the integrity anchor; the lock hash only
   detects local drift.

## 3. Multi-extension library (final design, approved)

Layout:

```text
repo root
  project-docs-manager/          # copy this folder to install the skill
    SKILL.md
    references/
    scripts/
    extensions/
      index.json                 # catalog: what exists and where
      installed.json             # lock: what is installed, at which ref/hash
  skill-extensions/              # not copied with the skill
    commit-messages/
      EXTENSION.md               # fetched on demand
```

`index.json` example:

```json
{
  "schema": 1,
  "extensions": [
    {
      "id": "commit-messages",
      "description": "Write commit messages with tests and verification evidence",
      "version": "1.0.0",
      "source": "https://github.com/rrkroms/agent-skills.git",
      "path": "skill-extensions/commit-messages",
      "ref": "<40-hex commit SHA>",
      "files": ["EXTENSION.md"]
    }
  ]
}
```

`installed.json` example:

```json
{
  "schema": 1,
  "installed": {
    "commit-messages": {
      "version": "1.0.0",
      "ref": "<40-hex commit SHA>",
      "files": {
        "EXTENSION.md": "sha256:<64 lowercase hex>"
      }
    }
  }
}
```

Rules:

- Unique ids, one folder per id.
- Fetch by pinned commit SHA, never a moving branch or a tag.
- The commit SHA is the pin and the integrity anchor; the catalog carries no expected hash.
- The lock hash is SHA-256 over UTF-8 bytes after CRLF/CR normalization. It detects local
  drift only; it is not an upstream signature.
- Instruction-only payload (Markdown), no executable code on fetch.
- Graceful absence: offline or fetch failure leaves the host skill working.
- Trust boundary: fetch only from the known skill repo remote.
- Discoverability: `SKILL.md` states which extensions exist and how to add them.

## 4. Commit message standard (carried from plan 001, final)

- Subject: `<type>(<scope>): <imperative summary>`; type in feat/fix/docs/refactor/perf/test/
  build/ci/chore/revert; optional lowercase scope; imperative; no trailing period; 50 target,
  72 hard.
- Body: required; explains problem, change, why; bullets only for enumerable details.
- `Tests:` required; exact command and result, or `not run (reason)`.
- `Verification:` required; validators, static checks, manual checks, outcomes.
- `Notes:` required when a limitation or follow-up exists.
- `Refs:` optional.
- Product repositories may keep their own subject convention; body and evidence sections stay
  mandatory.

## 5. Modes (final, approved)

- Keep existing modes: audit-only, standard (default), fast, resume.
- Add autonomous mode: approved.
- Autonomous clarification: it does NOT skip the audit phase; it skips only the Step 4
  approval gate. The audit (Steps 1-3) always runs and determines what gets written. Hard
  safety rules stay binding. Intelligence comes through the skill process (phases, decision
  procedures, verification), not free improvisation.
- Autonomous action set: Create and Update rows run without further confirmation. Fall back
  to the standard question only for an `UNKNOWN` profile key or an unanswered interview
  question. Replace still needs the user to name the file and say Replace. An audit table the
  user has not seen is not a reason to ask.

## 6. Decision log (final)

Rejected alternatives:

- `devkit.ps1 commit-message` new/check CLI: rejected. Hardcodes a format, adds a command
  nobody asked for; the feature is for agents, not the gateway.
- Plain profile file `.devkit/profile/COMMIT-MESSAGES.md`: rejected. Not discoverable, not
  linked into both harnesses.
- AGENTS.md only: rejected. Keeps only a pointer and the evidence invariant.
- Gateway enforcement / git.commitMessageCheck: rejected. Agent feature, not Git policy.
- Pre-installed feature inside the skill: rejected. The user wants an on-demand extension
  fetched from the skill repo remote, not a bundled feature.

Final decision: the on-demand extension machine in sections 2 and 3.

## 7. Engine import (revised)

- The project-docs-manager skill and its extension machine are the primary delivery.
- Engine default content remains available at `templates/skills/...` and can point at the
  same standard.
- Project override via `.devkit/profile/skills/` stays unchanged.
- Plan 001's commit standard and agent surfaces remain valid; plan 002 supersedes its
  delivery mechanism for the personal skill.

## 8. Resume point / next actions

Skill repository (F1-F8 fixes complete on branch):

- Branch `project-docs-manager` adds the review fixes after `593ddf8`:
  `df23833` commit pin + canonical hash policy, `3179650` autonomous Create+Update,
  `9bb1340` content moved to `skill-extensions/`, `2c8fdcf` catalog pinned to the move,
  `0aa880d` README fast path, `4091642` download claim, `30d4eeb` byte-stable build,
  `cb442a2` `.pytest_cache` skip.
- Original phase commits: `7ca050a` rename, `bdde071` extension library, `cad34d2`
  commit-messages content, `72c7d1e` registration, `7658e81` autonomous mode, `593ddf8`
  catalog re-pin after the split.
- Branch `project-aware-model-recommender`: `a1cb631` (21 commits, exact history).
- Archived: `archive/project-docs-generator-mixed` at `ca1a6d3`.
- `master` remains `3f75636`; the fixes are not merged. Remote `project-docs-manager` is
  `593ddf8`; the fixes are local until the user pushes.
- Installed copy at `~/.agents/skills/project-docs-manager` is synced to the fixed source;
  it has no extension content and its catalog ref is `9bb1340` (resolves locally; a remote
  fetch needs the push).

devkit-core (not started):

1. Ship the skill template under `templates/skills/project-docs-manager/` (phase 5).
2. Link project skills into OpenClaude and extend `validate` (phase 6).
3. Update the agent surfaces (phase 7).
4. Update docs and CHANGELOG; no version bump (owner-set).
5. Run the single pwsh test suite.

## 9. Current status

- Design: approved; extension layout, hash policy and autonomous rule revised after the
  F1-F8 review.
- Skill repository: F1-F8 fixes complete on `project-docs-manager`; pending push and merge.
- devkit-core import: not started.
- Plans: 001 (engine/agent surfaces) and 002 (extension machine) saved.

## 10. Rename decision (approved)

- Old name: `project-docs-generator`.
- New name: `project-docs-manager`.
- Reason: the skill audits, generates, verifies and maintains a docs set, so "manager"
  describes the scope better than "generator"; the `project-docs-` prefix stays, the id is
  unique, and it is clean kebab-case.

Migration steps:

1. Rename the skill source folder and repo folder to `project-docs-manager`. (done)
2. Update the frontmatter `name` display label. (done)
3. Update every reference: agent instructions, docs, plan files, `@skill-id` mentions and
   `skill` tool calls. (partly done; devkit-core phase 7 finishes it)
4. Re-link or re-install the skill at the user skill location. (done)
5. Treat it as a breaking rename: bump the skill version and record it in the skill changelog.
   (pending)
