# DevKit Core documentation

| Document | Audience | Contents |
|---|---|---|
| [Getting started](GETTING-STARTED.md) | New users | Install the runtime, init, setup, engine modes, first validation |
| [Commands](COMMANDS.md) | Users | Command options, skills, update, Git gateway, reports, exit codes |
| [Configuration](CONFIGURATION.md) | Users | Schema 2 fields, placeholders, validation rules |
| [Architecture](ARCHITECTURE.md) | Maintainers | Roles, package, runtime flow, Git gateway, links, state, safety |
| [Private data](PRIVATE-DATA.md) | Users | Private docs, datasets, secrets, collect/prune/restore |
| [Inventory](INVENTORY.md) | Users and maintainers | Unified private-data inventory, classification, scan/status/verify |
| [Troubleshooting](TROUBLESHOOTING.md) | Users | Common failures and recovery |
| [Glossary](GLOSSARY.md) | All | Vocabulary shared across the documents, with evidence |

## Reading order

1. [Getting started](GETTING-STARTED.md)
2. [Configuration](CONFIGURATION.md)
3. [Private data](PRIVATE-DATA.md) when the project has private inputs
4. [Architecture](ARCHITECTURE.md) when changing the engine

## Verification

Run the suite that matches the change while iterating:

```powershell
.\tests\Test-DevKitCore.ps1 -Suite Static
```

`Static` checks CLI help, agent templates, documentation and examples. The
integration suites are `Package`, `Core`, `Schema`, `Git`, `Private`, `Sync`,
`Reports`, `Folders` and `Workspace`; `Workspace` includes `Core`. Run everything before a
commit or release:

```powershell
.\tests\Test-DevKitCore.ps1 -Suite All
```

The suite covers plain folders, Git repositories, multi-repository workspaces,
superprojects, private data, workspace sync status, adoption, approved scoped
reset/uncommit, selective coordinated commits, approved local branches and
coordinated merge/cherry-pick with fail-closed recovery, submodule pin drift,
force replacement, backups, invalid input, the project DevKit repository, the
scoped Git gateway, policy denials, sanitized reports, skill installation,
portable update and the package build. It creates its fixtures under the
system
temporary directory and removes them afterwards.
Use `-KeepTestWorkspace` to inspect the fixtures. See `tests/README.md` for the
suite table.
