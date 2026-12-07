# DevKit Core documentation

| Document | Audience | Contents |
|---|---|---|
| [Getting started](GETTING-STARTED.md) | New users | Install, init, setup, first validation |
| [Commands](COMMANDS.md) | Users | Command options, Git gateway, reports, exit codes |
| [Configuration](CONFIGURATION.md) | Users | Every config field, placeholders, validation rules |
| [Architecture](ARCHITECTURE.md) | Maintainers | Layout, runtime flow, Git gateway, links, state, safety |
| [Private data](PRIVATE-DATA.md) | Users | Private docs, datasets, secret references |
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
project DevKit repository, the scoped Git gateway, policy denials and sanitized
reports. It creates its fixtures under the system temporary directory and
removes them afterwards. Use `-KeepTestWorkspace` to inspect the fixtures.
