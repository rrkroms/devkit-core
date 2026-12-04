# Configuration reference

The project config lives at `.devkit/config.json`. It is the only required
project input. DevKit reads it, generates the agent layer and writes state; it
does not keep a list of projects anywhere else.

## Full example

```json
{
  "schemaVersion": 1,
  "project": {
    "id": "acme-platform",
    "name": "Acme Platform"
  },
  "engine": {
    "mode": "vendored",
    "version": "0.1.0"
  },
  "workspace": {
    "kind": "multi-repo",
    "root": ".",
    "create": true
  },
  "repositories": [
    {
      "id": "api",
      "path": "api",
      "kind": "git",
      "required": true,
      "profile": ".devkit/profile/repos/api/AGENTS.md"
    }
  ],
  "instructions": {
    "profile": ".devkit/profile/AGENTS.md",
    "context": ".devkit/profile/CONTEXT.md"
  },
  "privateData": {
    "docs": {
      "source": ".devkit/private/docs",
      "target": "docs/private",
      "required": false
    },
    "datasets": [
      {
        "source": "D:/datasets/research",
        "target": ".devkit/mounts/research",
        "access": "read",
        "required": false
      }
    ],
    "secrets": ["OPENAI_API_KEY"]
  },
  "tools": {
    "opencode": true,
    "openclaude": false
  }
}
```

## Fields

### `schemaVersion`

Required integer. The current version is `1`. A different value is rejected so
that future format changes cannot be read silently.

### `project`

| Field | Required | Rules |
|---|---|---|
| `id` | yes | Lowercase kebab-case: `^[a-z0-9][a-z0-9-]*$` |
| `name` | yes | Human-readable display name |

The project id is used in generated file headers and state. It is not a
filesystem name.

### `engine`

| Field | Required | Rules |
|---|---|---|
| `mode` | yes | `vendored` or `global` |
| `version` | yes | Must match the installed engine `VERSION` |

`vendored` resolves the engine at `<project>/.devkit/engine`. `global` resolves
it at `%USERPROFILE%/.devkit/engine`, or under `DEVKIT_HOME` when that variable
is set.

### `workspace`

| Field | Required | Rules |
|---|---|---|
| `kind` | yes | `plain`, `multi-repo`, `superproject` or `mixed` |
| `root` | yes | Absolute path or a path relative to the project root. Default `.` |
| `create` | no | Create the workspace root when missing. Default `true` |

The project root contains `.devkit/`. The workspace root is where repositories,
`AGENTS.md`, `WORKSPACE_CONTEXT.md`, `.opencode/` and `.openclaude/` are placed.
They are the same directory unless `workspace.root` points elsewhere.

### `repositories`

An array. Each entry describes one repository. An empty array is valid for a
plain workspace.

| Field | Required | Rules |
|---|---|---|
| `id` | yes | Lowercase kebab-case, unique |
| `path` | yes | Absolute path or a path relative to the workspace root |
| `kind` | yes | `submodule`, `git` or `directory` |
| `required` | no | Fail when the repository is missing. Default `true` |
| `profile` | no | Path to the repository profile. Default `.devkit/profile/repos/<id>/AGENTS.md` |

Repository path rules:

- `directory` must exist and be a directory. Git is not required.
- `git` must exist and be the root of a Git repository.
- `submodule` must be a Git repository root, the workspace root must be a Git
  repository, `.gitmodules` must exist and `git submodule status` must show an
  initialized, pinned submodule.

The profile file is linked as `AGENTS.md` inside the repository. When the
repository is a Git repository, that link is added to its local
`.git/info/exclude`.

### `instructions`

| Field | Required | Rules |
|---|---|---|
| `profile` | yes | Path to the project profile. Default `.devkit/profile/AGENTS.md` |
| `context` | yes | Path to the project context. Default `.devkit/profile/CONTEXT.md` |

The profile is appended to the generated root `AGENTS.md`. The context is
copied to `WORKSPACE_CONTEXT.md`. When private docs are enabled, use
`.devkit/private/context/CONTEXT.md` so the context stays inside the excluded
private directory.

### `privateData`

All fields are optional.

| Field | Rules |
|---|---|
| `docs` | Object with `source`, `target` and optional `required` |
| `datasets` | Array of objects with `source`, `target`, `access` and optional `required` |
| `secrets` | Array of environment-variable names |

- `docs.source` and `datasets[].source` are paths relative to the project root
  or absolute paths. They may use placeholders.
- `docs.target` and `datasets[].target` are paths relative to the workspace root
  or absolute paths. They may use placeholders.
- `access` is `read`, `deny` or `write`. `read` allows reading but denies edits.
  `deny` denies reads and edits. `write` adds no restriction.
- Secret names must match `^[A-Za-z_][A-Za-z0-9_]*$`. Values are never stored.

### `tools`

| Field | Default | Meaning |
|---|---|---|
| `opencode` | `true` | Generate `.opencode/` and link it at the workspace root |
| `openclaude` | `false` | Generate `.openclaude/` and link it at the workspace root |

## Placeholders

Paths may contain these placeholders:

| Placeholder | Resolves to |
|---|---|
| `${project}` | Absolute project root |
| `${workspace}` | Absolute project root (same as `${project}`) |
| `${devkit}` | Absolute engine root |
| `${home}` | User profile directory |
| `${env:NAME}` | Value of environment variable `NAME`; fails when unset |

Placeholders are expanded recursively, up to 64 replacements. Unknown
placeholders and unset environment variables are errors.

## Validation rules

`devkit validate` and `devkit setup` reject a config when:

- `schemaVersion` is not `1`.
- `project.id` is missing or not lowercase kebab-case.
- `project.name` is missing.
- `engine.mode` is not `vendored` or `global`.
- `engine.version` is missing or differs from the installed engine.
- `workspace.kind` is not one of the supported values.
- A repository id or path is duplicated.
- A repository id is not lowercase kebab-case.
- A repository kind is not supported.
- A private docs entry is missing `source` or `target`.
- A dataset is missing `source` or `target`, or has an invalid `access`.
- A secret name is not a valid environment-variable name.

## Local overrides

Do not commit machine-specific values into `.devkit/config.json`. Use
`.devkit/config.local.json` for local overrides and `${env:NAME}` placeholders
for values that must come from the environment. DevKit excludes both
`.devkit/config.local.json` and `.devkit/state.json` from Git when the project
is a repository.

The backup root defaults to `%USERPROFILE%\.devkit\backups`. Set the
`DEVKIT_BACKUP_ROOT` environment variable to override it.
