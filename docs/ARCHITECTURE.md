# Architecture

## Goals

DevKit Core is a project-local engine:

- One `.devkit/` instance per project.
- No central registry of projects.
- The config is the only project input.
- Generated output is disposable and reproducible.
- Private data stays outside public repositories.
- The same engine supports plain folders, Git repositories, multi-repository
  workspaces and superprojects.

## Repository layout

```text
devkit-core/
├── devkit.ps1              # CLI entry point
├── devkit-git.ps1          # scoped Git gateway wrapper
├── VERSION                 # Engine version
├── src/
│   ├── DevKit.psd1         # Module manifest
│   ├── DevKit.psm1         # Module loader
│   ├── Lib/                # Paths, links, config, Git gateway, generation
│   └── Commands/           # init, setup, validate, doctor
├── templates/
│   ├── AGENTS.core.md      # Core instructions prepended to every project
│   ├── project/            # Profile and context starters
│   ├── opencode/           # OpenCode base config
│   ├── openclaude/         # OpenClaude agents and routing example
│   ├── agents/             # OpenCode agent definitions
│   └── skills/             # Engine-level skills (empty by default)
├── bootstrap/              # Optional global install
├── examples/               # Example configs
├── docs/                   # User documentation
└── tests/                  # Disposable integration tests
```

## Engine modes

| Mode | Engine location | Selected by |
|---|---|---|
| Vendored | `<project>/.devkit/engine/` | Default |
| Global | `%USERPROFILE%/.devkit/engine/` (`DEVKIT_HOME` overrides) | `engine.mode = "global"` |

Vendored mode copies `devkit.ps1`, `VERSION`, `src/`, `templates/` and `docs/`
into the project. The project remains usable if the original clone moves or is
deleted.

Global mode is installed by `bootstrap/Install-DevKit.ps1`. It is opt-in and
changes only when the user changes `engine.mode`. A project never switches modes
implicitly.

## Runtime flow

### `init`

1. Resolve the project root.
2. Generate a project id and display name when they are omitted.
3. Create `.devkit/`, `.devkit/profile/` and `.devkit/profile/repos/`.
4. Copy the profile and context starters when they do not exist.
5. Write `.devkit/config.json`, including the maintainer defaults.
6. Copy the engine into `.devkit/engine/` in vendored mode.
7. Create `.devkit` as a Git repository with `.gitignore`, local identity
   fallbacks and an optional initial commit.
8. Add `/.devkit` to the parent repository's `.git/info/exclude` when the parent
   is a Git repository.

`init` does not generate the agent layer. The user edits the config first.

### `setup`

1. Read and validate `.devkit/config.json`.
2. Resolve the engine and workspace roots.
3. Ensure `.devkit` is a valid Git repository and restore its `.gitignore`.
4. Write `.devkit/generated/AGENTS.md` from the core template and project
   profile.
5. Write `.devkit/generated/WORKSPACE_CONTEXT.md` from the project context.
6. Write `.devkit/generated/opencode/` and, when enabled,
   `.devkit/generated/openclaude/`.
7. Link the generated files and directories into the workspace root.
8. Verify configured repositories and link each repository profile as
   `AGENTS.md`.
9. Link private docs and datasets and add their targets to local excludes.
10. Link each configured `link` folder at its target, validate each `manage`
    target, and add the target to the nearest Git exclude when requested.
11. Write `.devkit/state.json` with the config hash.
12. Run validation unless `-SkipValidate` is set.

Generated directories are rebuilt on every `setup`. Links and regular files that
already match are left unchanged.

### `validate`

1. Read and validate the config.
2. Check the engine version and workspace root.
3. Check the generated files exist and contain the expected headers.
4. Check root links point to the generated files.
5. Check the generated OpenCode config has the expected default agent, `.env`
   deny and private-data rules.
6. Check the project DevKit repository is real, is not a link, has the required
   ignore entries and does not track ignored paths.
7. Check each repository exists and its `AGENTS.md` points to the profile.
8. Check private paths and their local excludes.
9. Check each configured folder: a `link` target points to its source, a
   `manage` target exists, and its Git exclude is present.
10. Recompute the config hash and compare it with `.devkit/state.json`.

Validation does not repair anything. It tells the user to run `setup` or
`setup -Force`. Uncommitted DevKit changes are reported as a warning.

## Generated layer

```text
.devkit/
├── .git/                   # project DevKit repository
├── .gitignore              # tracked ignore rules
├── config.json             # tracked
├── profile/                # tracked
│   ├── AGENTS.md
│   ├── CONTEXT.md
│   ├── agents/             # optional project agents
│   ├── skills/             # optional project skills
│   └── repos/<id>/AGENTS.md
├── private/                # tracked private project data
├── generated/              # ignored, disposable
│   ├── AGENTS.md
│   ├── WORKSPACE_CONTEXT.md
│   ├── secrets.example.env
│   ├── opencode/
│   └── openclaude/
├── engine/                 # ignored vendored engine
├── mounts/                 # ignored dataset mount points
├── reports/                # *.md tracked; git.log ignored
├── state.json              # ignored
└── config.local.json       # ignored
```

`.devkit/generated/` is disposable. Delete it and run `setup` to rebuild.
`devkit validate` and `devkit doctor` fail when `.devkit/.git` is missing or
invalid; `devkit setup` repairs it.

## Project DevKit Git gateway

The project DevKit repository is owned by the `project-devkit` agent and
operated only through `devkit-git.ps1` or `devkit.ps1 git`. The gateway pins
`-C` to `<project>/.devkit`, clears inherited `GIT_*` overrides and disables
hooks, external diff, textconv, pager, GPG signing and fsmonitor.

Policy classes:

| Class | Examples | `manual` | `ask` | `auto` |
|---|---|---|---|---|
| Read | `status`, `log`, `diff`, `config --local --get` | run | run | run |
| Write | `add`, `commit -m`, `branch`, `tag -m` | print | approve | run |
| Destructive | `reset`, `clean`, `restore`, `rm`, `rebase`, `merge`, `--amend` | print | approve | approve |
| Remote | `push`, `pull`, `fetch`, `remote add` | print | approve | approve |
| Denied | `submodule`, `config --global`, `-C`, aliases, credential URLs, `ext::` | deny | deny | deny |

Approval is per invocation. A denial is never converted into an approval by
passing `-Approve`. The gateway writes an audit record to
`.devkit/reports/git.log` and, when `git.onLimit` is `report`, a sanitized
capability report on denial.

## Agents and reports

Engine templates provide two primary roles:

- `project-devkit` is the default agent. It edits only `.devkit/**`, operates
  the DevKit Git gateway, collects private data through the private-data engine
  and creates reports. Its shell permissions deny everything except the DevKit
  CLI and the Git gateway.
- `project-coder` handles product source changes.

Reports are created locally in `.devkit/reports/` with `devkit.ps1 report`.
They contain schema, kind, timestamp, engine version, command token, exit code,
reason code and numeric counts only. `maintainer.reportTarget` and
`maintainer.reportRemote` record the two approved send targets: a local
`devkit-core` inbox and an optional issue URL. `report send` prepares either
target only after `-Approve`; it never uploads.


## Links and copies

- Directory links use a symbolic link when available and a junction otherwise.
- File links use a symbolic link when available. When file links are
  unavailable, generated files are copied instead.
- A copied file is valid only while its hash matches the generated source.
- `validate` accepts either a correct link or a byte-identical copy.
- Replacing a non-link path requires `-Force` and creates a backup first.

The engine never follows links while removing a tree. `Remove-DevKitTree`
removes reparse points as links, so removing `.devkit/generated/` cannot delete
engine templates through a directory junction.

## Git excludes

DevKit writes local excludes through `git rev-parse --git-path info/exclude`.
It never adds private or generated paths to a tracked `.gitignore` in a product
repository.

Parent project root excludes:

```text
/.devkit
/.devkit/engine
/.devkit/generated
/.devkit/private
/.devkit/state.json
/.devkit/config.local.json
/AGENTS.md
/WORKSPACE_CONTEXT.md
/.opencode
/.openclaude
```

The whole `/.devkit` entry is required. The per-path entries are kept for
backward compatibility with projects initialized before the DevKit repository
existed.

Repository excludes:

```text
/AGENTS.md
```

Private docs, dataset targets and folder targets with `exclude` enabled are
added when they are inside the workspace root. External mounts need no exclude.

The `.devkit` repository has its own tracked `.gitignore`:

```text
/engine/
/generated/
/mounts/
/state.json
/config.local.json
/backups/
/reports/git.log
/reports/*.tmp
```

Everything else in `.devkit` is eligible to be committed, including
`config.json`, `profile/`, `private/` and local `*.md` reports.

## State and hash

`.devkit/state.json` records:

- Schema version.
- Project id.
- Engine mode and version.
- Generation timestamp.
- Config hash.
- Link results.

The hash covers the project id, engine version, serialized config, profile and
context. `validate` recomputes it. A mismatch means the user changed an input
without running `setup`.

## Safety boundaries

- The engine never stores secret values.
- The engine never copies datasets.
- The engine never executes uploaded content or project binaries.
- The engine refuses to replace tracked or non-link paths without `-Force`.
- The engine refuses to remove non-link paths with the link remover.
- The engine does not move submodule pins.
- The engine never operates on a product repository through the DevKit Git
  gateway; its only Git scope is `<project>/.devkit`.
- The engine does not push, pull, fetch, rewrite history or change credentials
  without explicit approval. `manual` mode never runs writes.
- The engine creates sanitized reports locally; it never uploads or pastes a
  report without a separate user decision.

## Extensibility

- Add project agents in `.devkit/profile/agents/*.md`. They are linked into the
  generated OpenCode agents directory.
- Add project skills in `.devkit/profile/skills/<id>/`. They are linked into the
  generated OpenCode skills directory.
- Add repository profiles in `.devkit/profile/repos/<id>/AGENTS.md`.
- Keep engine-level templates generic. Product-specific rules belong in the
  project profile, not in the engine.
