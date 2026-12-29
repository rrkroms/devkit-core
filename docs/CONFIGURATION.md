# Configuration reference

The project config lives at `.devkit/config.json`. It is the only required
project input. DevKit reads it, generates the agent layer and writes state; it
does not keep a list of projects anywhere else.

The current schema is **2**. Schema 1 is not migrated: a schema 1 config is
rejected, because DevKit has no earlier project data to preserve. A schema newer
than 2 asks you to install a newer runtime. Create a new project with `devkit
init` or update an existing schema 2 project in place.

## Full example

```json
{
  "schemaVersion": 2,
  "project": {
    "id": "acme-platform",
    "name": "Acme Platform"
  },
  "engine": {
    "mode": "system",
    "version": "0.4.0-alpha.1"
  },
  "workspace": {
    "kind": "multi-repo",
    "root": ".",
    "create": true
  },
  "git": {
    "mode": "ask",
    "onLimit": "ask-user",
    "initialCommit": true
  },
  "maintainer": {
    "coreRepository": "",
    "reportTarget": "",
    "reportRemote": "https://github.com/rrkroms/devkit-core/issues"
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
  "folders": [
    {
      "id": "docs",
      "mode": "link",
      "source": "D:/project-docs",
      "target": "docs",
      "exclude": true,
      "required": true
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

Required integer. The current version is `2`. A different value is rejected so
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
| `mode` | yes | `system` or `portable` |
| `version` | yes | Runtime version recorded at `init` or `update` |

`system` is the default. The engine is the installed ROMS runtime, resolved from
`DEVKIT_RUNTIME_ROOT` when that variable is set, otherwise from
`<drive>:\roms\devkit` on the same drive as the running script. A system runtime
serves any project and stores no engine copy in the project.

`portable` copies the runtime payload and `runtime.json` into
`<project>/.devkit/engine`. A portable engine only serves its owner project or a
subdirectory of it; running it against another project is refused.

`init` records the running runtime version. `devkit update` moves a portable
project to the system runtime version and records it. Version ordering follows
SemVer 2.0.0 precedence: a prerelease is older than its associated release,
prerelease identifiers compare numerically or lexically as specified, and
`+build` metadata is ignored. A project whose recorded version differs from the
running engine still opens; `validate` warns, and compatibility is decided by
schema.

### `workspace`

| Field | Required | Rules |
|---|---|---|
| `kind` | yes | `plain`, `multi-repo`, `superproject` or `mixed` |
| `root` | yes | Absolute path or a path relative to the project root. Default `.` |
| `create` | no | Create the workspace root when missing. Default `true` |

The project root contains `.devkit/`. The workspace root is where repositories,
`AGENTS.md`, `WORKSPACE_CONTEXT.md`, `.opencode/` and `.openclaude/` are placed.
They are the same directory unless `workspace.root` points elsewhere.

### `git`

Controls the project DevKit Git gateway. The `.devkit` repository is always
created; this section controls how commands run.

| Field | Required | Rules |
|---|---|---|
| `mode` | no | `manual`, `ask` or `auto`. Default `ask` |
| `onLimit` | no | `ask-user` or `report`. Default `ask-user` |
| `initialCommit` | no | Create the first DevKit commit when the repository is empty. Default `true` |

`manual` runs read commands and prints writes for the user to run. `ask` runs
reads and requires approval for every write, remote or destructive action.
`auto` runs routine writes, but remote, destructive, credential, submodule and
force operations still require approval. See `docs/COMMANDS.md` for the full
policy.

`onLimit: "report"` writes a sanitized capability report to
`.devkit/reports/` when the gateway denies a command. It does not write a report
for an approval-required command or for a command that remains approvable.

The same `git.mode` governs the DevKit state changes an agent performs through
`devkit skills add/remove` and `devkit update`. Those commands have no
`-Approve` flag; the agent applies the mode.

### `maintainer`

Records where the `devkit-core` source lives and where sanitized reports go.

| Field | Required | Rules |
|---|---|---|
| `coreRepository` | no | Absolute path or a path relative to the project root. Empty is allowed |
| `reportTarget` | no | Local path or `http(s)` URL. Empty is allowed |
| `reportRemote` | no | `http(s)` URL. Empty is allowed |

`init` sets `reportRemote` from the running runtime's `runtime.json`. Pass
`-ReportRemote` to override it. Pass `-CoreRepository` to record a local
`devkit-core` checkout; `init` then sets `reportTarget` to
`<coreRepository>/reports/inbox` when that path is a Git checkout.

A local send target is resolved in this order: a non-URL `reportTarget`, then
`<coreRepository>/reports/inbox`. A remote send target is resolved in this
order: `reportRemote`, then an `http(s)` `reportTarget`.

Reports are always created locally first; sending is a separate user decision.
`devkit report -ReportAction send` always offers both targets:

- `-SendTarget local` copies the report to the local target, verifies the
  SHA-256 hash and prints the destination. A missing target directory is created
  only after approval.
- `-SendTarget remote -Approve` posts or prepares the sanitized issue. When the
  target is the packaged default, the runtime has a valid `reportRepo`, and `gh`
  is installed and authenticated, DevKit runs `gh issue create` and prints the
  issue URL. An overridden target, a missing `gh` or a failed `gh` call prepares
  a sanitized `.issue.md` body next to the local report and prints the URL for
  manual submission. Without `-Approve`, no network call is made.

If no target is configured, the project DevKit agent asks the user for the
`devkit-core` checkout path or issue URL and saves it in the config.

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

### `folders`

An array. Each entry declares one file or folder that DevKit should manage. An
empty array is valid. Unlike `repositories`, a folder does not need to be a Git
repository, and no profile file is generated.

| Field | Required | Rules |
|---|---|---|
| `id` | yes | Lowercase kebab-case, unique |
| `mode` | no | `link` or `manage`. Default `link` |
| `source` | link only | Absolute path or a path relative to the project root |
| `target` | yes | Absolute path or a path relative to the workspace root |
| `exclude` | no | Add the target to the nearest Git exclude. Default `true` |
| `required` | no | Fail when the source or target is missing. Default `true` |

The target must stay inside the workspace root and must not be a reserved path
such as `.devkit`, `.opencode` or `.openclaude`. No target may contain a `.git`
path segment. Targets must not overlap each other or a private-data target, must
not equal or contain a configured repository, and must not equal the repository
`AGENTS.md` link. A target may live inside a repository.

#### `link` mode

`source` and `target` must not overlap. `setup` creates a directory link when
the source is a folder, or a file link when the source is a file. A directory
link is live: files and subfolders created inside the target are immediately
visible in the source, and the other way around. DevKit does not copy the
folder and does not need to rescan it.

```json
"folders": [
  {
    "id": "docs",
    "mode": "link",
    "source": "D:/project-docs",
    "target": "docs",
    "exclude": true,
    "required": true
  }
]
```

#### `manage` mode

`source` is not used. The target must already exist inside the workspace.
DevKit does not create a link; it checks that the target exists and, when
`exclude` is true, adds it to the nearest Git exclude. Use this for an existing
folder that must stay out of Git without being moved or linked. Changing an
existing `link` entry to `manage` does not remove the existing link.

```json
"folders": [
  {
    "id": "uploads",
    "mode": "manage",
    "target": "uploads",
    "exclude": true,
    "required": true
  }
]
```

If `exclude` is true and the target is inside a Git repository, DevKit adds the
target to that repository's local `.git/info/exclude`. This keeps external or
private content out of Git without changing a tracked `.gitignore`.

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
- `docs.required` defaults to `false`; `datasets[].required` defaults to `true`.
- `access` is `read`, `deny` or `write`. `read` allows reading but denies edits.
  `deny` denies reads and edits. `write` adds no restriction.
- Secret names must match `^[A-Za-z_][A-Za-z0-9_]*$`. Values are never stored.

`devkit private collect` is the separate move-and-link flow for existing data.
It writes `.devkit/private/manifest.json` and is not configured here. There is no
`privateData.files[]` arbitrary-file allowlist. The manifest also holds the
unified inventory of private inputs and local-only metadata; see
`docs/PRIVATE-DATA.md` and `docs/INVENTORY.md`.

### `tools`

| Field | Registry default | Meaning |
|---|---|---|
| `opencode` | `true` | Generate `.devkit/generated/tools/opencode/` and link `.opencode/` at the workspace root |
| `openclaude` | `false` | Generate `.devkit/generated/tools/openclaude/` and link `.openclaude/` at the workspace root |

The packaged `templates/tools.json` owns the registry defaults. An explicit
`tools.<id>` boolean wins when present; an omitted value uses `defaultEnabled`.
An enabled ID absent from the registry is an error. Init flags override only
their own IDs, and omitted flags preserve the registry defaults.

`.devkit/generated/tools.json` records enabled tools as generated output only.
The canonical `.devkit/generated/skills/` tree combines installed skills from
`.devkit/skills/<id>/`, neutral project skills from `.devkit/profile/skills/`
and overlays from enabled `.devkit/profile/tools/<id>/skills/` trees. Every
enabled tool consumes that shared tree. Overlay agents remain scoped to their
owning tool; neutral `.devkit/profile/agents/*.md` files remain OpenCode-only.
Different overlay content for an existing agent or skill ID stops setup, while
identical duplicates collapse. A disabled tool's overlay stays on disk but does
not contribute.

`.devkit/profile/tools/` is local-only migrated or user-authored input, not
generated output. Setup ignores it through `/profile/tools/` and never commits
it. See `docs/COMMANDS.md` for the explicit `-Force` real-folder migration.

A project can also track shared per-tool defaults in
`.devkit/profile/tool-templates/<tool-id>/`. Template trees are optional,
tracked by the project DevKit repository and never created, modified or
committed by DevKit commands; the team authors and commits them like any other
profile file. Setup resolves the OpenCode config from engine defaults, then the
tracked template, then the local overlay: non-permission properties override
earlier layers, the `permissions` array comes from the most specific layer that
supplies one (local, then template, then engine), missing engine and
private-data rules are appended, exact duplicates collapse and `default_agent`
stays `project-devkit`. Copy-adapter configs are copied verbatim: local overlay
first, then tracked template, then engine template. Template agents and
arbitrary entries are additive: new IDs are generated, byte-identical
duplicates collapse to the earlier source, and different content for an
existing ID stops setup with exit `4`. Templates cannot define `skills`;
shared skills belong in `.devkit/profile/skills/`. A disabled tool does not
consume its template, but its template tree is still validated. Setup and
validate refuse tracked template trees with absolute or `..` paths, links that
escape the project or target reserved managed paths, secret-like names or
content, or unknown tool IDs.

### Project DevKit repository

`.devkit` is always its own Git repository. The engine writes
`.devkit/.gitignore` with these entries:

```text
/engine/
/generated/
/mounts/
/state.json
/config.local.json
/backups/
/reports/git.log
/reports/*.tmp
/private/.staging/
/private/*.tmp
/skills/*/
/profile/tools/
```

The repository tracks `config.json`, `profile/` except `profile/tools/`,
`private/`, `skills/lock.json`, local `*.md` reports and `.gitignore`. Installed
skill content under `skills/<id>/` and local tool overlays under
`profile/tools/` are ignored. Installed skills are reproducible; overlays are
persistent user input. Tracked tool templates under `profile/tool-templates/`
are persistent shared input the team commits deliberately. The parent project
excludes `/.devkit` as a whole through `.git/info/exclude`. DevKit never adds
`.devkit` content to a tracked `.gitignore` in the parent.

The repository starts without a remote. DevKit never configures one and never
pushes implicitly; a remote added by the user is used through the gateway after
approval or by an approved `devkit sync -SyncAction fetch|pull|push` that names
it explicitly. Remote URLs with credentials, user information, control
characters or disallowed transports are refused, displayed URLs are redacted
and credentials are never stored. Approved history rewriting is limited to
`devkit sync -SyncAction rebase -ConfirmHistoryRewrite`, which never contacts
remotes and publishes nothing.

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

- `schemaVersion` is not `2`.
- `project.id` is missing or not lowercase kebab-case.
- `project.name` is missing.
- `engine.mode` is not `system` or `portable`.
- `engine.version` is missing.
- `workspace.kind` is not one of the supported values.
- `git.mode` is not `manual`, `ask` or `auto`.
- `git.onLimit` is not `ask-user` or `report`.
- `git.initialCommit` is not a boolean.
- `maintainer.coreRepository` or `maintainer.reportTarget` contains a control
  character.
- `maintainer.reportTarget` uses a non-HTTP URL scheme.
- `maintainer.reportRemote` contains a control character or is not an `http(s)`
  URL.
- A repository id or path is duplicated.
- A repository id is not lowercase kebab-case.
- A repository kind is not supported.
- A folder id is duplicated or not lowercase kebab-case.
- A folder target is duplicated.
- A folder `mode` is not `link` or `manage`.
- A folder is missing `target`.
- A `link` folder is missing `source`.
- A `manage` folder defines `source`.
- A folder `exclude` or `required` value is not a boolean.
- A private docs entry is missing `source` or `target`.
- A dataset is missing `source` or `target`, or has an invalid `access`.
- A secret name is not a valid environment-variable name.

`validate` additionally fails when the configured engine is missing, is not a
runtime, has an incomplete payload, or changed since the last `setup`.

## Local overrides

Do not commit machine-specific values into `.devkit/config.json`. Use
`${env:NAME}` placeholders for values that must come from the environment.
`.devkit/config.local.json` is ignored by the project DevKit repository, but
DevKit does not merge it into the config. Keep machine-specific overrides in
environment variables instead.

The parent project excludes `/.devkit` as a whole. DevKit does not read a
user-profile configuration; every project owns its config.
