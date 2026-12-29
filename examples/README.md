# Examples

| Example | Shows |
|---|---|
| `plain/config.json` | A single plain folder; `.devkit` is still its own Git repository |
| `multi-repo/config.json` | Independent Git repositories under one workspace root |
| `superproject/config.json` | Git submodules pinned by a superproject |
| `private-data/config.json` | Private docs, an external dataset mount and secret names |
| `folders/config.json` | A live link to an external folder such as `docs/` |

The examples use schema 2 and the default `system` engine mode. Copy an example
over `.devkit/config.json` after `init`, adjust the project id, name, paths and
engine version, then run `setup`.

The examples use `"engine": { "version": "0.4.0-alpha.1" }`. Replace that value with the
version printed by `devkit version`. `init` records the running runtime version
automatically; the examples are for hand-written configs.

`plain/config.json` shows the optional `git` and `maintainer` sections. When
they are omitted, `git.mode` defaults to `ask`, `git.onLimit` to `ask-user`,
`git.initialCommit` to `true` and the maintainer values are empty. The examples
set `maintainer.reportRemote` to the packaged default issue URL so a remote
report can be prepared or posted without further editing.

To use a different engine in one example, change `engine.mode` to `portable`.
Then run the project's own engine for the first `setup`:

```powershell
C:\dev\my-project\.devkit\engine\devkit.ps1 setup -Path C:\dev\my-project
```

A portable engine only serves its owner project or a subdirectory of it.
