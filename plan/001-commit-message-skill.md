# Plan 001 — Commit-message skill for project and core agents

- Status: **superseded in part by plan 002** — the commit standard and agent surfaces remain
  valid; the delivery mechanism is now the project-docs-manager on-demand extension machine.
- Scope owner: `devkit-core` only
- Target release: none; DevKit is alpha and the owner sets `VERSION` and tags.
- Approved on: 2026-12-07
- Supersedes: the earlier `devkit.ps1 commit-message` CLI proposal and the
  `docs/COMMIT-MESSAGES.md`-only proposal. Both are rejected.

## 1. Problem this solves

A completed change was reported to the user without stating which tests ran.
The commit message that followed also had no test or verification evidence. The
work itself was fine; the record was not. Nothing in the engine, the agents or
the templates required that evidence, so it was easy to leave out.

The fix is not another validator. It is a rule the agents always see, plus one
editable place that owns the message format, plus the actual message shape.

## 2. What is approved

1. A **skill** named `commit-message` is the single place that defines the
   commit-message format.
2. The engine ships a default skill; a project may override it by placing a
   skill with the same id in `.devkit/profile/skills/commit-message/`.
3. The generated `AGENTS.md` carries a short, always-on pointer to the skill and
   to the evidence invariant, because skills are loaded on demand and a commit
   rule must not depend on the agent choosing to load it.
4. Both project agents use it: `project-coder` (product commits) and
   `project-devkit` (`.devkit` commits).
5. The `core-maintainer` agent gets its own tracked core skill and reads
   `docs/COMMIT-MESSAGES.md`; it still never commits.
6. **No CLI command.** No `devkit.ps1 commit-message`, no
   `src/Lib/CommitMessage.ps1`, no `DevKit.psd1` export.
7. **No Git gateway change.** No commit interception, no config switch, no hook,
   no `devkit-git.ps1` edit. The gateway is a scope boundary, not an editor.
8. The test suite is run with `pwsh` only. Windows PowerShell 5.1 stays a
   syntax-compatibility target, not a second execution.

## 3. Rejected alternatives

| Alternative | Why rejected |
|---|---|
| `devkit.ps1 commit-message new/check` | A hardcoded format nobody asked for, a command agents may not call, and a formatter that cannot know the real test result. It also fights the project when the format changes. |
| A plain `.devkit/profile/COMMIT-MESSAGES.md` | Not discoverable, not linked into both harnesses, and another one-off convention next to the profile. A skill already has a home, a description and a load path. |
| Fold the rules into `AGENTS.md` only | `AGENTS.md` grows without limit and the format ends up in two places. It keeps the pointer, not the format. |
| Enforce in `devkit-git.ps1` | Out of scope for agents, needs message parsing, `-m`/`-F` handling, editor commits and a config switch. Rejected by the user: the feature is for agents. |
| Run both PowerShell editions in tests | Slower, two environments to keep green, and 5.1-only failures hide 7+ behaviour. One run on `pwsh`; compatibility is protected by syntax, not by a second run. |

## 4. Research basis for the standard

- **Conventional Commits 1.0.0** — subject grammar
  `<type>(<scope>): <description>`, optional body, optional footers, `!` and
  `BREAKING CHANGE`.
- **Chris Beams, *How to Write a Git Commit Message*** — 50-character subject
  target, 72-character hard limit, imperative mood, no trailing period, body
  wrapped at 72, explain why rather than how.
- **Google engineering practices** — the first line must stand alone; the body
  explains what, why, context and shortcomings.
- **Git `SubmittingPatches`** — state the problem, justify the approach, record
  discarded alternatives, include tests, run `git diff --check`.
- **This repository's history** — `feat(scope): summary`, a prose body, detail
  bullets and a final `Tests:` line (`78375b1`, `ed4bb2b`). The new message is a
  superset: same subject and body style, plus a mandatory `Verification:` block.

## 5. The standard the skill defines

```text
<type>(<scope>): <imperative summary>

Why the change is needed, what behaviour changes, and the trade-offs.
Wrap prose at 72 characters. Use bullets only for enumerable details.

- Optional detail
- Optional detail

Tests: <exact command and result, or "not run (reason)">

Verification: <validators, static checks, manual checks and outcomes>

Notes: <known limitation or follow-up>

Refs: <issue, PR or specification>
```

Rules:

- Type is one of `feat`, `fix`, `docs`, `refactor`, `perf`, `test`, `build`,
  `ci`, `chore`, `revert`.
- Scope is optional, lowercase, one word.
- Subject is imperative, has no trailing period, targets 50 characters and must
  not exceed 72.
- Body is required and explains the problem, the change and why this approach.
  It does not list files or narrate the diff.
- `Tests:` is required. Exact command and result. If tests were not run, write
  `Tests: not run (docs-only change)`. Omitting the line is never allowed, and
  claiming a test that was not run is forbidden.
- `Verification:` is required. Whatever was actually checked: `devkit setup`,
  `devkit validate`, `git diff --check`, a manual smoke check, a workspace
  validator.
- `Notes:` is required when a limitation or follow-up exists.
- No secret values, credentials, restricted data or report-unsafe content.
- One logical change per commit. If the body needs three unrelated sections,
  split the commit.
- A product repository with its own subject convention keeps that subject
  format; the body and the evidence sections are still mandatory. The guide
  records the project's subject format in `.devkit/profile/AGENTS.md` under
  `Conventions → Commit messages`.

## 6. Artifact 1 — engine skill template

New file: `templates/skills/commit-message/SKILL.md`

Frontmatter (OpenCode/OpenClaude skill convention):

```yaml
---
name: commit-message
description: Write the commit message for this project. Use before every commit to record the subject, the body, the tests and the verification.
---
```

Body outline:

1. When to use it — before any commit, including documentation-only and
   configuration-only commits.
2. The project's own convention wins on the subject; this skill supplies the
   required body and evidence.
3. The message skeleton from section 5.
4. The rules from section 5, written as short bullets.
5. Two examples: one feature with tests, one configuration-only commit with
   `Tests: not run (configuration-only change)`.
6. Anti-patterns: `update`, `fix stuff`, past-tense subject, hidden test
   omission, diff narration, claiming a test that was not run, secret values.
7. Reminder that the agent shows the message with the completion report and
   commits only after human approval.

Keep the file short enough to be read in one pass. It is instructions, not an
essay; the long-form rationale lives in `docs/COMMIT-MESSAGES.md`.

`templates/skills/.gitkeep` can be removed once the first skill exists.

## 7. Artifact 2 — core skill and reference document

New files in `devkit-core`:

- `.opencode/skills/commit-message/SKILL.md` — the maintainer's skill. Same
  invariants, plus: this repository's history uses Conventional Commits with a
  `Tests:` line; the maintainer presents the message and never commits.
- `docs/COMMIT-MESSAGES.md` — the long-form reference: rationale, research,
  full examples, anti-patterns, and the `pwsh`-only test policy. The core skill
  points to it instead of duplicating the rationale.

`.opencode/agents/core-maintainer.md` changes:

- Add a `Commit messages` section: draft the message using the skill, include
  `Tests:` and `Verification:`, present it to the developer with the diff, and
  never commit.
- Replace step 6 ("run both test suites" with two commands) with one command:

  ```powershell
  pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1
  ```

- Remove the `powershell *Test-DevKitCore.ps1*` allow rule so the second edition
  cannot be run by habit.
- Keep `pwsh *Test-DevKitCore.ps1*` allowed.

## 8. Artifact 3 — generator fix for OpenClaude project skills

Today `src/Lib/Generator.ps1`:

- `New-DevKitGeneratedOpenCode` links engine skills, then project skills
  (lines ~293-296), so a project override wins.
- `New-DevKitGeneratedOpenClaude` links only engine skills (line ~317-319), so a
  project override never reaches OpenClaude.

Fix: after the engine templates line in `New-DevKitGeneratedOpenClaude`, add:

```powershell
Add-DevKitLinkedTemplateItems -SourceDirectory (Join-Path $ProjectRoot '.devkit/profile/skills') -TargetDirectory $SkillsTarget -Kind Directory
```

`Add-DevKitLinkedTemplateItems` calls `Set-DevKitLink` with `-Force`, so the
later project skill replaces the engine link with the same name. Processing
order is the override mechanism; do not reorder.

Also extend `Test-DevKitProject.ps1` so `validate` requires the generated
OpenClaude `skills` directory and, when a project skill exists, the linked
override.

## 9. Artifact 4 — agent instruction surfaces

| File | Change |
|---|---|
| `templates/AGENTS.core.md` | New short section, e.g. under `Change workflow`: "Before committing, load the `commit-message` skill. Every commit states `Tests:` and `Verification:`. Never claim a test that was not run. A docs-only or configuration-only change says `not run (reason)`." Add the skill to the `Skills` section as a required-before-commit skill. |
| `templates/project/.devkit/profile/AGENTS.md` | `Conventions → Commit messages:` becomes "Follow the `commit-message` skill. Record this project's subject format and any stricter rule here." |
| `templates/agents/project-coder.md` | Add a `Before committing` paragraph: load the skill, run the affected tests and `devkit validate`, write the message in the project format with `Tests:` and `Verification:`, include it in the completion report, commit only after human approval. Add `*devkit.ps1 validate*` and the skill load path if needed; the coder already has edit and skill permissions. |
| `templates/openclaude/agents/project-coder.md` | Same rule in prose. OpenClaude does not discover skills natively, so it reads `.opencode/skills/commit-message/SKILL.md` through the root link, matching the existing skill instruction. |
| `templates/agents/project-devkit.md` | In `Routine maintenance`, require the skill for every `.devkit` commit; message goes through the gateway with `git commit -F <file>`. The gateway does not inspect it. Add `*devkit.ps1 commit-message*`? **No** — there is no such command. No shell allowlist change is needed. |
| `templates/openclaude/agents/project-devkit.md` | Same rule in prose. |

The skill id is `commit-message`, the directory is
`.opencode/skills/commit-message/SKILL.md` and `.openclaude/skills/commit-message/SKILL.md`
after generation.

## 10. Versioning and documentation

- Version and tag: owner-set only; this plan does not bump `VERSION` or
  `src/DevKit.psd1`.
- `CHANGELOG.md` → new owner-titled entry: engine skill, project override support,
  OpenClaude project-skill fix, agent workflow, `pwsh`-only test policy.
- `docs/COMMIT-MESSAGES.md` → new reference (section 7).
- `docs/README.md` → add the new document to the table and reading order.
- `docs/ARCHITECTURE.md` → Extensibility: engine skills ship in
  `templates/skills`, project skills override by id, both harnesses link both.
- `docs/GETTING-STARTED.md` → mention the skill in the generated layout and the
  override recipe.
- `docs/TROUBLESHOOTING.md` → add "a project skill did not override the engine
  skill" (rerun `devkit setup`, check the id matches exactly).
- `README.md` → one line pointing at the skill and the evidence rule.
- Every documented test command becomes
  `pwsh -NoProfile -ExecutionPolicy Bypass -File <path>`; no bare
  `.\tests\Test-DevKitCore.ps1` example remains.
- Example configs need no change; the skill is not config-driven.

## 11. Tests to add to `tests/Test-DevKitCore.ps1`

Add these assertions to the existing generated-project fixture (no new
PowerShell version matrix):

1. `devkit setup` creates `.opencode/skills/commit-message/SKILL.md` and
   `.openclaude/skills/commit-message/SKILL.md`.
2. The skill file contains the required frontmatter `name: commit-message` and a
   non-empty `description`.
3. The skill body contains `Tests:` and `Verification:` and the
   `not run (reason)` rule.
4. A project override at `.devkit/profile/skills/commit-message/SKILL.md`
   replaces the engine skill link in both generated harnesses and its content is
   readable through the link.
5. Generated `AGENTS.md` contains the commit-message pointer and the evidence
   invariant.
6. `templates/agents/project-coder.md`, the OpenClaude coder, both
   `project-devkit` templates and `.opencode/agents/core-maintainer.md` mention
   `commit-message` and `Tests:`.
7. `core-maintainer.md` contains exactly one test command and it starts with
   `pwsh`; the `powershell *Test-DevKitCore.ps1*` permission is gone.
8. No engine source exports a commit-message command: assert `devkit.ps1` help
   has no `commit-message` command and `src/Lib/CommitMessage.ps1` does not
   exist. This pins the "no CLI" decision.

Follow the existing harness conventions: `Write-Check`, `Assert-Content`,
`\r?$` in regexes for CRLF files, and fixtures under the test temporary root.

## 12. Verification for the implementation commit

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1
```

That single run is the whole matrix. The implementation's own commit message
must follow the new standard it introduces, for example:

```text
feat(skills): add the commit-message skill for project and core agents

Add an engine skill that defines the commit-message format and require
tests and verification evidence in every commit. Link project skills into
the OpenClaude harness so a project can override the default.

Tests: pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 (N checks passed).

Verification: devkit setup and devkit validate passed on a disposable fixture.
```

## 13. Out of scope

- No `devkit.ps1 commit-message` command, library, parameter or psd1 export.
- No Git gateway validation, hook, interception or new config field.
- No change to private-data collection, reports or the shell boundary.
- No product-repository names, paths or contracts in the engine.
- No second PowerShell edition in the test matrix.
- No Win2Droid or Win2Droid DevKit changes. That DevKit is reference-only and
  must not be written to.

## 14. Implementation order

1. `templates/skills/commit-message/SKILL.md` and delete `templates/skills/.gitkeep`.
2. `src/Lib/Generator.ps1` OpenClaude project-skill link, plus
   `src/Commands/Test-DevKitProject.ps1` validation.
3. Agent templates: `AGENTS.core.md`, `templates/project/.devkit/profile/AGENTS.md`,
   both `project-coder` and both `project-devkit` files.
4. Core surfaces: `.opencode/skills/commit-message/SKILL.md`,
   `.opencode/agents/core-maintainer.md` (skill, `Tests:`/`Verification:`,
   `pwsh`-only), `docs/COMMIT-MESSAGES.md`.
5. Docs and `CHANGELOG.md`; no `VERSION` or `src/DevKit.psd1` bump.
6. Tests in `tests/Test-DevKitCore.ps1`.
7. Run the suite once with `pwsh`, then report the diff and the commit message.

## 15. Repository state at time of approval

- `devkit-core` branch `main`, clean working tree.
- `HEAD` is `ed4bb2b` — `feat(private): add private data engine and report delivery`,
  the completed `0.3.0` work (29 files, private-data engine, report send,
  installer marker, shell boundary, 341-check suite).
- `VERSION` is `0.3.0`.
- `devkit-core` has **no Git remote**; commits are local and the user runs them.
- `templates/skills/` contains only `.gitkeep`; this plan adds the first real
  skill.
- `templates/agents/project-devkit.md` currently allows only `devkit.ps1
  setup|validate|doctor|private|report|version` and `devkit-git.ps1`; this plan
  needs no permission change there.

## 16. Open choice, not blocking

Whether `plan/` should be tracked by `devkit-core` or excluded locally. Default:
tracked, because this repository is the private maintainer repo and the plan is
project documentation. If it should stay local, add `plan/` to
`.git/info/exclude`, not to the tracked `.gitignore`.
