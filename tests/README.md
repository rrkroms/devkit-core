# DevKit tests

`Test-DevKitCore.ps1` is the runner. Test bodies live in `cases/` and are
selected with `-Suite`. The default is `All`.

Run only the suite that matches the change while iterating:

| Suite | Covers | Typical change |
|---|---|---|
| `Static` | CLI help, agent templates and size budgets, documentation, examples | Docs, help text, agent prompts, task context |
| `Package` | Version, package build and manifest | Build or packaging |
| `Core` | Plain workspace, skills, roles, portable mode and update | Config, generator, runtime |
| `Schema` | Schema matrix, payload enumeration, command rename | Config schema or payload |
| `Git` | Git gateway, recovery, tracked paths, multi-repo | Gateway or repository policy |
| `Private` | Collect, prune, restore, caps, links, rollback, inventory and registration | Private data |
| `Sync` | Status, adoption, scoped reset/uncommit, selective commit gates, local branch create/switch, coordinated merge/cherry-pick and explicit-remote fetch/pull/push with fail-closed recovery, partial publication reporting, approved rebase with backup refs and rollbacks, workspace checkpoints, snapshots, mount links, submodule pins and rollback | Workspace sync |
| `Templates` | Tracked tool templates, local overlays, precedence, permission merging, agent and entry conflicts, validation refusals, reset preservation and portable update | Tool templates |
| `Reports` | Local and remote report sending | Reports |
| `Folders` | Managed folder links and Git excludes | Folders |
| `Workspace` | Superproject, backup, invalid input, doctor, exit codes | Workspace or exit codes |

Examples:

```powershell
# Docs, help or agent template change
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite Static

# One integration area
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite Sync

# Full suite before a commit or release
pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite All
```

`Workspace` automatically includes `Core` because its doctor and exit-code
checks use the plain-workspace fixture. Other suites are independent and create
their own fixtures.

The runner still builds and extracts the real `.rms` before the cases, so every
suite tests the packaged runtime. `-KeepTestWorkspace` keeps the temporary
fixtures for inspection.
