# Examples

| Example | Shows |
|---|---|
| `plain/config.json` | A single plain folder; `.devkit` is still its own Git repository |
| `multi-repo/config.json` | Independent Git repositories under one workspace root |
| `superproject/config.json` | Git submodules pinned by a superproject |
| `private-data/config.json` | Private docs, an external dataset mount and secret names |
| `folders/config.json` | A live link to an external folder such as `docs/` |

Copy an example over `.devkit/config.json` after `init`, adjust the project id,
name, paths and engine version, then run `setup`.

The examples use `"engine": { "version": "0.2.0" }`. Replace that value with
the version printed by `devkit.ps1 version`.

`plain/config.json` shows the optional `git` and `maintainer` sections. When
they are omitted, `git.mode` defaults to `ask`, `git.onLimit` to `ask-user`,
`git.initialCommit` to `true` and the maintainer values are empty.
