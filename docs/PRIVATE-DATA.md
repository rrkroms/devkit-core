# Private data

DevKit treats private data as three separate concerns:

| Kind | Mechanism | Copied? |
|---|---|---|
| Private docs | Link from the workspace to a private source | No |
| Datasets | External read-only mount | No |
| Secrets | Environment-variable names only | Never |

The engine never stores secret values and never copies dataset contents.

## Private docs

```json
"privateData": {
  "docs": {
    "source": ".devkit/private/docs",
    "target": "docs/private",
    "required": false
  }
}
```

- `source` is relative to the project root or absolute.
- `target` is relative to the workspace root or absolute.
- `required` controls whether a missing source fails `setup` and `validate`.
  The default is `false`, so a new project can be set up before the docs exist.

`setup` creates a link at `docs/private` pointing to
`.devkit/private/docs`. The target is added to the workspace root's local Git
exclude when it is inside the workspace.

The generated OpenCode config denies edits under the docs target. Private docs
remain readable so agents can use them as context, but they cannot be changed.

Place private docs under `.devkit/private/docs`, which is excluded from Git.
Never move them into a tracked public directory.

When `init` enables private docs, it also moves the project context file to
`.devkit/private/context/CONTEXT.md` and points `instructions.context` there.
Both paths are inside `.devkit/private/`, so the context is excluded from Git.
Use the same path when writing the config by hand:

```json
"instructions": {
  "profile": ".devkit/profile/AGENTS.md",
  "context": ".devkit/private/context/CONTEXT.md"
}
```

## Datasets

```json
"datasets": [
  {
    "source": "D:/datasets/research",
    "target": ".devkit/mounts/research",
    "access": "read",
    "required": false
  }
]
```

- `source` is an external directory or file. It may use `${home}`,
  `${env:NAME}` and other placeholders.
- `target` is the mount point inside the workspace.
- `access` is `read`, `deny` or `write`.
- `required` controls whether a missing source fails setup. The default is
  `true` for datasets.

`read` denies edits but allows reads. `deny` denies reads and edits. `write`
adds no restriction. The rules are written into the generated OpenCode config.

Datasets are mounted by link, not copied. Removing the link does not remove the
source.

## Secrets

```json
"secrets": ["OPENAI_API_KEY", "DATABASE_URL"]
```

Only environment-variable names are allowed. Names must match
`^[A-Za-z_][A-Za-z0-9_]*$`.

`setup` writes `.devkit/generated/secrets.example.env` with empty values:

```text
# Required environment variables. Values are never stored by DevKit.
OPENAI_API_KEY=
DATABASE_URL=
```

`validate` reports whether each variable is set in the current process. It never
prints the value.

Set secrets in the user environment or in a local, ignored file that the
project loads itself. Do not add a secret value to:

- `.devkit/config.json`
- `.devkit/profile/**`
- `.devkit/generated/**`
- `AGENTS.md`
- `WORKSPACE_CONTEXT.md`
- a tracked `.gitignore`
- a commit, issue, prompt or log

## Generated permission rules

Private-data rules are appended to the OpenCode base permissions:

```json
{ "action": "edit", "resource": "docs/private/**", "effect": "deny" }
```

Datasets with `access: "read"` or `access: "deny"` add an edit deny. Datasets
with `access: "deny"` also add a read deny.

The rules use workspace-relative paths with forward slashes. They are generated
from the config on every `setup`.

## Git excludes

Private targets inside the workspace root are added to
`.git/info/exclude`, not to a tracked `.gitignore`. This keeps private path names
out of the public repository.

Example local exclude:

```text
# DevKit local builder paths (managed by devkit.ps1)
/.devkit/private/
/docs/private/
/.devkit/mounts/research/
```

If a private target is outside the workspace root, no exclude is needed.

## Threat notes

- A link is not an access-control boundary. Use filesystem ACLs or OS accounts
  for real isolation.
- An agent can read a private document if the tool permissions allow it. Denying
  edits does not prevent disclosure.
- Do not put restricted data in a prompt, fixture, log or model context.
- The engine does not scan private data for malware or personal information.
- Removing `.devkit/` removes the links and generated files. It does not remove
  the private sources or dataset mounts.
