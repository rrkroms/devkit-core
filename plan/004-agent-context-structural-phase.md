# 004 - Agent context structural phase

> Status: Approved structure; corrected after the tool-discovery, plan-merge and
> safety reviews on 2026-12-14. Phases 1-2 complete; phase 3 pending.
> Release: part of the owner-approved `0.4.0` scope. This phase keeps `VERSION`
> and the package manifest at `0.4.0`; only the owner creates tags or pushes.
> Baseline: `c80d2fb` (lean prompts and on-demand task context) and `f5a721a`
> (the explicit agent context rule). This plan follows those commits; it does
> not supersede them.

## 1. Problem

The current source keeps agent definitions in `templates/agents/<id>.md` and
`templates/openclaude/agents/<id>.md`, while task context lives in a separate
`templates/agent-context/<agent>/` tree. The generator produces
`.devkit/generated/agent-context/`, `.devkit/generated/opencode/` and
`.devkit/generated/openclaude/` through hardcoded OpenCode and OpenClaude
functions.

The approved correction is:

1. One canonical folder per agent, containing its definition and its
   task-context files.
2. Tool/integration folders named `tools/`, not `harvesters/`.
3. One canonical skills tree shared by every tool.
4. A generated tool registry at `.devkit/generated/tools.json`.
5. Links are created only by commands such as `devkit setup`. No symlinks exist
   in the source templates or the RMS package.

## 2. Verified tool constraints

These are tested facts, not assumptions. They constrain the design.

| Check | Result |
|---|---|
| OpenCode root `.opencode` junction to a generated folder | Works. |
| OpenClaude root `.openclaude` junction to a generated folder | Works; the existing workspace already uses it. |
| Tool `agents/<agent>.md` file symlink to a canonical definition | Discovered by both OpenCode and OpenClaude. |
| Nested Markdown under a tool `agents/` tree | Registered as an agent by both tools. OpenCode uses a path-derived ID such as `probe-agent_context/task`; OpenClaude registered the nested probe as `probe-nested-task`. |
| Hidden context folder under the OpenCode `agents/` tree | Still registered (`.probe-hidden_context/task`); hiding the folder does not help. |

Evidence commands used in disposable probe projects:

```powershell
opencode --standalone debug agents
openclaude agents --setting-sources project
```

Consequences:

- Task-context `.md` files must never be placed in a tool's `agents/` tree.
- The agent can still read its task context. File access uses the `read` tool;
  it does not require the file to be inside `.opencode/agents/` or
  `.openclaude/agents/`. The definition must route to the canonical path, for
  example `.devkit/generated/agents/project-devkit/git.md`.
- Therefore `<agent>_context/` inside a symlinked tool `agents/` tree is not a
  valid alternative layout.

OpenCode and OpenClaude definitions are not interchangeable today:

- OpenCode frontmatter uses fields such as `mode` and `permissions`.
- OpenClaude frontmatter uses fields such as `name`, `maxSteps` and
  `disallowedTools`.
- `project-coder` and `researcher` also have different OpenCode and OpenClaude
  bodies, not merely different frontmatter.

A single shared definition file linked into both tools would therefore change
agent behavior. This phase must preserve the per-tool definitions.

## 3. Terms

| Term | Meaning |
|---|---|
| **Canonical agent folder** | `templates/agents/<agent>/` in source and `.devkit/generated/agents/<agent>/` in a project. |
| **Definition variant** | `AGENT.md` for OpenCode or `AGENT.openclaude.md` for OpenClaude inside the same canonical agent folder. |
| **Task-context file** | `git.md`, `private-data.md`, `reports.md`, `setup.md`, or another procedure file owned by that agent. |
| **Canonical skills tree** | `.devkit/generated/skills/`, assembled from installed and profile skills. |
| **Tool folder** | `.devkit/generated/tools/<tool-id>/`, containing tool config plus links (or verified fallback copies) of that tool's definitions and access to the shared canonical skills tree. |
| **Source tool registry** | `templates/tools.json`, packaged in the RMS and read by the engine. |
| **Generated tool registry** | `.devkit/generated/tools.json`, a per-project record of enabled tools and resolved generated paths. |
| **Profile tool overlay** | Persistent, local-only user-owned tool content at `.devkit/profile/tools/<tool-id>/`; never cleared by setup. |

## 4. Decisions

1. Each agent owns one canonical folder. Its task-context files live beside its
   definition variants in that folder.
2. This phase moves the existing OpenCode and OpenClaude definitions into that
   folder as `AGENT.md` and `AGENT.openclaude.md`. It does **not** unify their
   frontmatter or bodies. Body deduplication is a separate later decision.
3. OpenCode links to `AGENT.md`; OpenClaude links to `AGENT.openclaude.md`.
   If a definition-file symlink cannot be created, `setup` falls back to a
   byte-identical copy. Validation accepts either the correct link or identical
   content.
4. A tool's generated `agents/` directory contains only top-level
   `<agent>.md` definition links or approved fallback copies. It contains no
   task-context files and no nested agent/context directories.
5. Agents read task context from `.devkit/generated/agents/<agent>/<topic>.md`.
   Every definition that routes to task context must use that path.
6. `templates/tools.json` is the packaged source of tool structure. The
   generated `.devkit/generated/tools.json` is output only; it never drives
   generation and is never user-edited.
7. Root `.opencode` and `.openclaude` link to their generated tool folders.
8. An existing real root tool folder migrates through a staged, non-destructive
   path: back up, stage the overlay and generate/verify the replacement, then
   replace the root path. A failed migration leaves the original folder usable.
   Real-folder migration requires explicit `-Force`; managed-link retargeting
   does not (decision 9). User content is never moved into
   `.devkit/generated/`, because setup clears and rewrites that tree.
9. Root tool directories use a symlink or junction. A shared skills directory
   uses a directory link, with a copy fallback only when validation can compare
   its complete content. A root link that resolves inside `.devkit/generated/`
   is DevKit-managed and may be retargeted by `setup` without `-Force`; any other
   existing path still requires `-Force`. All links and fallback copies are
   generated artifacts. Source templates and the RMS package contain only
   regular files.
10. `devkit validate` checks the layout but never migrates or mutates it.
11. Existing neutral `.devkit/profile/agents/*.md` files retain their current
    OpenCode-only behavior. Agents migrated into
    `.devkit/profile/tools/<tool-id>/agents/` are inputs only to that tool;
    neither kind of profile agent is copied implicitly into another tool.
12. `setup` removes stale generated tool folders and stale managed root links
    for disabled tools and the old layout. It never deletes a real user-owned
    root tool directory during cleanup.
13. `.devkit/profile/tools/` is local-only. `setup` adds `/profile/tools/` to
    the project DevKit `.gitignore` and never stages or commits it.
    `.devkit/profile/agents/` and `.devkit/profile/skills/` stay tracked as
    before.
14. Profile overlay skills join the one shared canonical skills tree, so they
    are visible to every enabled tool. Skills are tool-agnostic; tool-specific
    behavior belongs in that tool's agents or config. Only overlays of enabled
    tools contribute; a disabled tool's overlay remains on disk but is not
    assembled. Installed skills are the base; neutral
    `.devkit/profile/skills/` overrides the same ID as today. Two tool overlays,
    or an overlay and the winning neutral/installed skill, may not provide
    different content for the same ID; identical duplicates collapse and a
    conflict stops setup.
15. Project enablement is explicit config first: `config.tools.<id>` wins when
    present, otherwise the source registry `defaultEnabled` applies, and an
    enabled state for an unknown tool ID is an error. A new ordinary tool
    therefore needs a registry entry, its templates and an enablement surface.

## 5. Final structures

### 5.1 Core source

```text
templates/
├── agents/
│   ├── project-devkit/
│   │   ├── AGENT.md
│   │   ├── AGENT.openclaude.md
│   │   ├── git.md
│   │   ├── private-data.md
│   │   ├── reports.md
│   │   └── setup.md
│   ├── project-coder/
│   │   ├── AGENT.md
│   │   └── AGENT.openclaude.md
│   ├── researcher/
│   │   ├── AGENT.md
│   │   └── AGENT.openclaude.md
│   ├── backup-coder/
│   │   ├── AGENT.md
│   │   └── AGENT.openclaude.md
│   └── documentation-manager/
│       ├── AGENT.md
│       └── AGENT.openclaude.md
├── opencode/
│   └── opencode.base.json
├── openclaude/
│   └── settings.routing.example.json
└── tools.json
```

`templates/agent-context/` and the old loose definition files are removed after
the move. Agents without task context have only their definition variants.

### 5.2 Project generated state

```text
.devkit/
├── generated/
│   ├── AGENTS.md
│   ├── WORKSPACE_CONTEXT.md
│   ├── agents/
│   │   └── <agent>/
│   │       ├── AGENT.md
│   │       ├── AGENT.openclaude.md
│   │       └── <topic>.md
│   ├── skills/
│   │   └── <skill-id>/
│   ├── tools.json
│   └── tools/
│       ├── opencode/
│       │   ├── opencode.json
│       │   ├── agents/
│       │   │   └── <agent>.md -> ../../../agents/<agent>/AGENT.md
│       │   └── skills -> ../../skills
│       └── openclaude/
│           ├── settings.routing.example.json
│           ├── agents/
│           │   └── <agent>.md -> ../../../agents/<agent>/AGENT.openclaude.md
│           └── skills -> ../../skills
└── profile/
    ├── agents/
    ├── skills/
    └── tools/
        └── <tool-id>/       # local-only migrated/user overlay, if any
```

Root links:

```text
.opencode   -> .devkit/generated/tools/opencode
.openclaude -> .devkit/generated/tools/openclaude
```

`.devkit/profile/tools/` is local-only: setup ensures `/profile/tools/` is in
the project DevKit `.gitignore` and never commits the overlay.

The relative targets above document intent. The implementation may continue to
use the existing normalized absolute `Set-DevKitLink` targets; if so, moving a
project requires rerunning `devkit setup`, and the docs must say so.

Only enabled tools are generated. The existing project config booleans
`tools.opencode` and `tools.openclaude` are the explicit enablement input; the
registry `defaultEnabled` only fills a missing key (decision 15). When an
enabled tool is later disabled, setup removes its generated tool folder and
managed root link; a real root folder is left for the explicit migration path
instead of being deleted.

## 6. Tool registries

### 6.1 Packaged source registry

`templates/tools.json` describes structure, not project enablement. Suggested
schema:

```json
{
  "schema": 1,
  "tools": [
    {
      "id": "opencode",
      "rootLink": ".opencode",
      "generatedRoot": "tools/opencode",
      "configTemplate": "opencode/opencode.base.json",
      "configTarget": "opencode.json",
      "configAdapter": "opencode",
      "agentDefinition": "AGENT.md",
      "agentDirectory": "agents",
      "skillDirectory": "skills",
      "defaultEnabled": true
    },
    {
      "id": "openclaude",
      "rootLink": ".openclaude",
      "generatedRoot": "tools/openclaude",
      "configTemplate": "openclaude/settings.routing.example.json",
      "configTarget": "settings.routing.example.json",
      "configAdapter": "copy",
      "agentDefinition": "AGENT.openclaude.md",
      "agentDirectory": "agents",
      "skillDirectory": "skills",
      "defaultEnabled": false
    }
  ]
}
```

The generic generator loop owns directory creation, definition links or
fallback copies, skill links or verified fallback copies, root links and
registry output. Small named config adapters remain for behavior that is
genuinely tool-specific: the `opencode` adapter merges the
base config, private-data permission rules and `default_agent`; the `copy`
adapter copies a config template unchanged.

A new tool with ordinary definition links and copy-style config should require
only a registry entry plus templates. A tool with new config semantics requires
a named adapter; the registry does not pretend to eliminate that code.

Enablement resolution is explicit config first: `tools.<id>` in the project
config wins when present; otherwise `defaultEnabled` from this registry applies.
An enabled state for an unknown tool ID is an error. Adding an ordinary tool
therefore needs one registry entry, its templates and an enablement surface
(registry default plus init flag); it never duplicates the canonical agent or
skill trees.

### 6.2 Generated project registry

`.devkit/generated/tools.json` records the enabled tools and their resolved
project-relative paths, root links, definition variants and registry schema
version. Validation and future tool consumers may read it. Setup regenerates it
from the source registry plus project config; it is never an input to
generation. A tampered generated registry therefore cannot change the next
setup result.

## 7. Existing tool-folder migration

When `setup` finds a real `.opencode` or `.openclaude` directory for an enabled
tool instead of a managed link, migration is staged and non-destructive. A real
folder for a disabled tool is reported and left untouched. Before any change,
verify the real folder is not tracked by the parent project or DevKit
repository; if it is tracked, stop and report the `git rm --cached` step.
Migration never removes tracked content silently.

1. Back up the real root folder with the existing backup machinery before any
   change. The backup is a full copy; the overlay intentionally holds only
   user-owned content.
2. Copy it into a staging overlay. If the final
   `.devkit/profile/tools/<tool-id>/` destination already exists, stop and
   report it; never merge or overwrite silently. While copying, classify
   entries: skip links that resolve inside `.devkit/generated/`,
   `.devkit/skills/` or `.devkit/profile/`, and skip agent/skill copies that
   are byte-identical to their current source (using the whole-tree comparison
   helper for a skill directory), because those are regenerated. Config files
   are the exception: copy their effective content even when they are links into
   `.devkit/generated/` or `.devkit/profile/`, so user edits survive. Preserve
   real user content and report what was skipped.
3. Promote the staged copy to the final overlay path, recording that this
   migration created it. Treat it as generator input for this attempt; it
   becomes persistent only after the root swap succeeds:
   - overlay `agents/*.md` files are linked into that tool's generated `agents/`
     directory alongside canonical definitions;
   - overlay skill directories join the shared canonical skills tree, which is
     visible to every enabled tool (decision 14);
   - an overlay `opencode.json` is used as the OpenCode config base, preserving
     unrelated settings, after which DevKit-managed rules are applied;
   - other overlay config files are preserved and exposed through the generated
     tool folder according to the tool adapter;
   - every remaining top-level overlay entry, such as `command/` or `plugins/`,
     is linked into the generated tool folder under the same name, with the
     normal copy fallback. A name that collides with a DevKit-managed entry
     stops setup instead of being silently replaced.
4. Generate and validate the new tool folder while the real root folder is
   still in place.
5. Create and verify the replacement root link at a temporary path, then swap
   it with the real root folder. Keep the backup until the post-swap validation
   succeeds; do not use a remove-then-link sequence as the only copy.
6. On any failure, remove any temporary link and the overlay this migration
   created, restore the original root folder if it was moved, and leave the
   original usable.
7. A rerun is idempotent and never deletes a previously existing profile
   overlay. After migration, the overlay copies are the editable source; the
   original root folder remains only as a backup.

A real-folder migration requires explicit `-Force`; without it, `setup` stops
before generating or changing anything and reports the migration command.
`-DryRun` reports the planned migration and changes nothing.
`.devkit/profile/tools/` is local-only (decision 13).

An overlay agent/skill ID that exactly duplicates the same content is skipped.
A conflicting ID stops setup with a clear error; no silent override. Overlay
agents are tool-specific: an agent under `profile/tools/opencode/` is never
linked into OpenClaude, and vice versa. Existing neutral
`.devkit/profile/agents/*.md` files remain OpenCode-only, matching current
behavior. This phase does not infer cross-tool compatibility from frontmatter.
Nested agent directories remain out of scope: they are preserved in the overlay
but not linked, and setup reports them.

An existing root link to the old `.devkit/generated/opencode` or
`.devkit/generated/openclaude` path resolves inside `.devkit/generated/`, so it
is DevKit-managed and `setup` retargets it to `tools/<id>/` without requiring
`-Force`. The normal tracked-path refusal still applies: setup never rewrites a
tracked root link silently. `validate` reports drift but performs no migration.

## 8. Implementation phases and commit boundaries

Follow `plan/README.md`: implement one phase at a time, run affected suites
while iterating, run the full `tests\Test-DevKitCore.ps1` before each phase
commit, and include `Tests:` and `Verification:` evidence. Do not push or tag.

### Phase 1 - Canonical agent folders

Commit subject: `refactor(agents): move agent context into canonical agent folders`

- Move each `templates/agents/<id>.md` to `templates/agents/<id>/AGENT.md`.
- Move each `templates/openclaude/agents/<id>.md` to
  `templates/agents/<id>/AGENT.openclaude.md`.
- Move `templates/agent-context/<agent>/<topic>.md` into the same agent folder
  and remove `templates/agent-context/`.
- Generate `.devkit/generated/agents/<agent>/` from those folders, including
  task-context files with their generated headers. Update
  `New-DevKitGeneratedOpenCode`, `New-DevKitGeneratedOpenClaude` and the
  task-context generator to read the canonical folders.
- Keep `devkit setup` working in this phase: the existing `.opencode` and
  `.openclaude` tool roots link each agent name to the correct new definition
  variant (`AGENT.md` or `AGENT.openclaude.md`).
- Clear and regenerate `.devkit/generated/agents/` so a removed or renamed
  agent leaves no stale folder, and remove the stale generated
  `.devkit/generated/agent-context/` tree.
- Update the task routers in both `project-devkit` definition variants to
  `.devkit/generated/agents/project-devkit/<topic>.md`.
- Update `templates/AGENTS.core.md` to name
  `.devkit/generated/agents/<agent>/<topic>.md`. Keep the source path
  `templates/agents/<agent>/<topic>.md` in the core-maintainer rule only, not in
  the always-loaded project core.
- Update validation, tests and docs for the canonical paths, including a test
  that setup still produces working `.opencode` and `.openclaude` roots after
  the move. The old generated tool roots may remain until phase 2, but they must
  be generated from the new canonical folders, not the removed old source.

### Phase 2 - Generic tools layout and registries

Commit subject: `feat(generator): generate tool folders from a tool registry`

- Add packaged `templates/tools.json` and schema validation that rejects
  duplicate IDs, unknown adapters, missing templates and unsafe relative roots.
- Replace the hardcoded OpenCode/OpenClaude structural generation with the
  registry loop plus named config adapters.
- Generate canonical `skills/` from installed skills first, then neutral
  `.devkit/profile/skills/` with today's override order; generate `tools/<id>/`,
  per-variant definition links or byte-identical fallback copies, the shared
  skills link or verified copy, and `.devkit/generated/tools.json`.
- Retarget root `.opencode` and `.openclaude` to `tools/<id>/`; links that
  resolve inside `.devkit/generated/` are replaced without `-Force`. A real root
  folder for an enabled tool is never replaced in this phase: setup stops with
  a migration-required message, and phase 3 adds the migration path. Other
  existing links or files still require `-Force`.
- Make setup, validation and `devkit init` iterate the same source registry and
  project enablement config; init flags override the registry defaults, and
  omitted flags must not coerce a tool to true (use nullable flag values).
- Generate the new enabled tool folders before removing stale folders and
  managed root links for disabled tools and the pre-registry layout; never
  delete a real user-owned root directory as part of cleanup.
- Preserve the current OpenCode-only routing for neutral
  `.devkit/profile/agents/*.md` files.
- Update tests and docs, including removal of the old generated tool paths.

### Phase 3 - Existing tool-folder migration

Commit subject: `feat(setup): migrate existing tool folders into profile overlays`

- Implement the staged, persistent profile-overlay migration and collision
  policy in section 7, including explicit `-Force` and dry-run reporting.
- Add `/profile/tools/` to the project DevKit required ignores; never stage or
  commit the overlay.
- Add enabled tools' overlay agents/skills/config inputs to generation and
  validation; overlay skills are shared by design, overlay agents stay
  tool-scoped. Assemble the shared tree as installed, neutral profile, then
  enabled tool overlays; an overlay may replace an earlier skill only with
  byte-identical content.
- Keep overlay agents scoped to their owning tool; do not infer cross-tool
  compatibility from frontmatter.
- Add idempotence, conflict, preservation, failed-migration and
  local-only-tracking tests.
- Update migration docs, `docs/TROUBLESHOOTING.md` and the completion notes.

### Final verification after phase 3

- Rebuild `build/devkit-0.4.0.rms` without changing `VERSION` or the manifest
  version, reinstall it with `roms install`, and verify a fresh project.
- Rebuild/reinstall earlier during implementation whenever a test needs the
  installed runtime to contain the changed generator or templates.

## 9. Test plan

Automated:

- Canonical source folders contain the expected definition variants and
  task-context files; `templates/agent-context/` is gone.
- Generated definition variants are byte-identical to their source; generated
  task-context files match the generated form, including their headers.
- The packaged source registry is valid and is present in the RMS payload; the
  generated registry exists and lists only enabled tools. Overwriting the
  generated registry does not change the next setup result. Schema validation
  rejects duplicate IDs, unknown adapters, missing templates and unsafe roots.
- Each enabled tool folder contains its config, per-tool definition links or
  byte-identical fallback copies, and a shared skills link or verified copy.
  Disabled tools and the old layout leave no stale generated folder or managed
  root link. `.devkit/generated/agent-context/` is absent after phase 1.
- Every tool definition link resolves to the correct variant for that tool;
  every fallback copy is byte-identical to that variant.
- A simulated file-link failure produces an identical definition copy and
  validation still passes. A differing directory copy of the skills tree fails
  validation through a whole-tree comparison helper.
- Neutral profile agents remain OpenCode-only; a tool overlay's agents never
  appear in another tool. Overlay skills are shared by design across enabled
  tools, conflicting skill IDs stop safely, and a disabled tool's overlay stays
  on disk without contributing agents or skills.
- Explicit `config.tools.<id>` wins over registry `defaultEnabled`, and an
  enabled unknown tool ID fails.
- **Negative discovery guard:** no nested `.md` files and no task-context files
  exist under any generated `tools/<id>/agents/` tree.
- Both `project-devkit` variants route every task area to an existing canonical
  context file, and no prompt still references `generated/agent-context`.
- Root links resolve to `tools/<id>/`; validation detects drift. An old managed
  root link inside `.devkit/generated/` retargets without `-Force`; a non-DevKit
  link still requires it. Before phase 3, a real root tool folder for an enabled
  tool is left untouched and setup reports that migration is required.
- Migration preserves a custom pre-existing agent, skill, config setting and an
  arbitrary overlay entry such as `command/`, while skipping DevKit-managed
  links and byte-identical generated copies; collisions stop safely; rerunning
  setup is idempotent. A tracked real root folder stops migration without
  changes and reports the untrack step. Without `-Force`, a real-folder
  migration stops without changes, and a simulated failure leaves the original
  folder usable.
- A successful migration adds `/profile/tools/` to the DevKit ignore file and
  stages no overlay content for commit.
- Source templates and the RMS package contain no symlinks.
- Run targeted suites while iterating, then the full suite on PowerShell 7 and
  the applicable Windows PowerShell 5.1 static checks. Do not hardcode the old
  229/99 check counts as the goal; counts will increase.

Manual smoke verification in a fresh generated project when the tools are
installed:

```powershell
opencode --standalone debug agents
openclaude agents --setting-sources project
```

Confirm the expected agent IDs are present and no `<agent>/<topic>` or
`<agent>_context/<topic>` context file has been registered as an agent.

## 10. Definition of done

- [ ] `templates/agents/<agent>/` contains the correct definition variants and
      agent-owned task-context files; the old loose definitions and
      `templates/agent-context/` are removed.
- [ ] `.devkit/generated/agents/<agent>/` holds byte-identical definition
      variants and the generated task-context form.
- [ ] Both `project-devkit` definition variants route to
      `.devkit/generated/agents/project-devkit/<topic>.md`; the project core
      uses that generated path and the core-maintainer rule uses the source
      `templates/agents/<agent>/<topic>.md` path.
- [ ] Packaged `templates/tools.json` drives generic structural generation;
      `.devkit/generated/tools.json` is generated output only.
- [ ] `tools/opencode/` and `tools/openclaude/` contain config plus their own
      definition variants through links or verified copies, and access to the
      shared canonical skills tree.
- [ ] No task-context or nested Markdown file appears in a tool `agents/` tree.
- [ ] Root `.opencode` and `.openclaude` link to the new tool folders.
- [ ] Disabled tools and the old generated layout leave no stale generated
      folders or managed root links; real user-owned directories are never
      deleted during cleanup.
- [ ] Existing real tool folders migrate through the staged `-Force` path to
      persistent profile overlays without losing user agents, skills or
      unrelated config settings; a failure leaves the original folder usable.
- [ ] `.devkit/profile/tools/` is local-only, ignored by the project DevKit Git
      repository and never committed; overlay skills are shared by design while
      overlay agents stay tool-scoped.
- [ ] Old managed root links retarget without `-Force`; other existing paths
      still require it.
- [ ] Source templates and the RMS package contain no symlinks.
- [ ] The full suite passes, the `0.4.0` package is rebuilt and reinstalled, and
      a fresh project passes validation and the manual discovery smoke check.

## 11. Out of scope

- Unifying OpenCode and OpenClaude agent bodies/frontmatter into one file, or
  adding an `agent.json`/frontmatter renderer.
- Nested profile-agent directories, nested tool `agents/` trees, or cross-tool
  nested agent-ID parity.
- Changing the current OpenCode-only routing of neutral profile agents.
- Changing OpenCode or OpenClaude agent discovery behavior.
- Making task-context files appear inside a tool's `agents/` directory.
- Per-tool private skill trees; overlay skills are shared by design in this
  phase.
- The ROMS-util `.bat` shim BOM issue.
- Version bumps, tags, pushes or release publication.
