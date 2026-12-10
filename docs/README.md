# DevKit Core documentation

| Document | Audience | Contents |
|---|---|---|
| [Getting started](GETTING-STARTED.md) | New users | Install the runtime, init, setup, engine modes, first validation |
| [Commands](COMMANDS.md) | Users | Command options, skills, update, Git gateway, reports, exit codes |
| [Configuration](CONFIGURATION.md) | Users | Schema 2 fields, placeholders, validation rules |
| [Architecture](ARCHITECTURE.md) | Maintainers | Roles, package, runtime flow, Git gateway, links, state, safety |
| [Private data](PRIVATE-DATA.md) | Users | Private docs, datasets, secrets, collect/prune/restore |
| [Troubleshooting](TROUBLESHOOTING.md) | Users | Common failures and recovery |

## Reading order

1. [Getting started](GETTING-STARTED.md)
2. [Configuration](CONFIGURATION.md)
3. [Private data](PRIVATE-DATA.md) when the project has private inputs
4. [Architecture](ARCHITECTURE.md) when changing the engine

## Verification

Run the disposable integration suite:

```powershell
.\tests\Test-DevKitCore.ps1
```

The suite covers plain folders, Git repositories, multi-repository workspaces,
superprojects, private data, force replacement, backups, invalid input, the
project DevKit repository, the scoped Git gateway, policy denials, sanitized
reports, skill installation, portable update and the package build. It creates
its fixtures under the system temporary directory and removes them afterwards.
Use `-KeepTestWorkspace` to inspect the fixtures.
