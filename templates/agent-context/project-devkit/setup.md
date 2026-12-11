# DevKit setup, engine and skills

Load this file for setup, validate, doctor, engine updates or skill changes.

## Engine entry point

Use `devkit` for a system project. For a portable project, use
`<project>\.devkit\engine\devkit.ps1`. If `devkit` is not on `PATH`, use
`$env:DEVKIT_RUNTIME_ROOT\devkit.ps1` when that variable is set, otherwise
`<drive>:\roms\devkit\devkit.ps1`. Run the engine with `help` for the current
command list and options. Never edit the installed runtime or `.devkit/engine/`.

## Update

- A system project updates when the user runs `roms install devkit`; never run
  `roms` yourself.
- A portable project updates only with `devkit update -Path <project>`. It
  copies the system runtime, runs setup and rolls back on failure. It refuses an
  older source unless the user approves `-Force`.

## Setup and validation

After changing `.devkit/config.json`, `.devkit/profile/**` or the engine version,
run:

```powershell
devkit setup -Path <project>
devkit validate -Path <project>
```

Use `devkit doctor -Path <project>` for environment and repair checks.
`devkit init` is user-run for a new project; do not run it against an existing
project.

Never edit `.devkit/generated/` or the root `.opencode/` and `.openclaude/`
links. Keep generated output disposable. Add project agents and skills under
`.devkit/profile/agents/` and `.devkit/profile/skills/`.

## Skills

Catalogue skills install to `.devkit/skills/<id>/` from the pinned
`templates/skills/catalog.json` and are recorded in `.devkit/skills/lock.json`.
Use:

```powershell
devkit skills -Path <project> -SkillAction list|add|remove|status
```

- `add` and `remove` take `-SkillId <id>`.
- `devkit update` and `devkit skills -SkillAction add|remove` follow `git.mode`
  and take no `-Approve` flag.
- Never edit installed skill content. Project-authored skills stay in
  `.devkit/profile/skills/` and are linked by `devkit setup`.
- Preserve user-managed files under a skill's `extensions/` directory.
- `skills/lock.json` is kept for review and commit; installed content under
  `skills/*/` is ignored.
