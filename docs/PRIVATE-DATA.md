# Private data

DevKit treats private data as four separate concerns:

| Kind | Mechanism | Copied? |
|---|---|---|
| Private docs | Link from the workspace to a private source | No |
| Datasets | External read-only mount | No |
| Secrets | Environment-variable names only | Never |
| Collected data | Move into `.devkit/private`, link the original path back | Yes, once |

The engine never stores secret values and never copies dataset contents.
Collected data is copied into the project DevKit repository, which stays
private and separate from every product repository.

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

Place private docs under `.devkit/private/docs`. The product repository never
sees them because its local exclude contains `/.devkit`. The project DevKit
repository tracks `.devkit/private/`, so the data stays versioned privately,
separate from every product repository. Never move private docs into a tracked
product directory.

When `init` enables private docs, it also moves the project context file to
`.devkit/private/context/CONTEXT.md` and points `instructions.context` there.
Both paths are inside `.devkit/private/`, so product Git never sees them; the
DevKit repository tracks them privately. Use the same path when writing the
config by hand:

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
  `true`.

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
# DevKit local builder paths (managed by DevKit)
/.devkit
/.devkit/private/
/docs/private/
/.devkit/mounts/research/
```

If a private target is outside the workspace root, no exclude is needed.

`collect` also adds the original path to the nearest product repository's local
exclude, so the replacement link does not appear as an untracked change. A file
that is already tracked is refused; untrack it first if that is intended.

## Collecting private data

The project DevKit agent uses the private-data engine. It never deletes first
and never deletes a tracked or dirty file.

```powershell
# Copy, hash and commit; the original stays in place as a link
devkit private -Path C:\dev\my-project -PrivateAction collect `
  -PrivateSource notes/research.md -Approve

# Check every manifest entry
devkit private -Path C:\dev\my-project -PrivateAction verify

# Delete the original link only after the copy is committed
devkit private -Path C:\dev\my-project -PrivateAction prune `
  -PrivateId <id> -Approve

# Put the original back
devkit private -Path C:\dev\my-project -PrivateAction restore `
  -PrivateId <id> -Approve

devkit private -Path C:\dev\my-project -PrivateAction list
```

`collect` refuses:

- Files tracked by a product repository.
- Files with uncommitted changes.
- Paths outside the project or outside `.devkit/private`.
- Links, `.git` metadata and content already under `.devkit`.
- Known secret names such as `.env`, `*.pem`, `*.key`, `*.pfx`, `id_rsa` and
  credential files.

It copies into `.devkit/private/.staging/`, compares the source and staging
SHA-256 hashes, moves the verified copy into place, removes the source and links
the original path back. A file becomes a file link; a directory becomes one
entry-folder junction. The original path is added to the nearest product
repository's local exclude. If link creation or the exclude fails, DevKit
removes the partial link and restores the source.

It then writes `.devkit/private/manifest.json` and commits the manifest and the
collected copy through the gateway. Without `-Approve` the copy and manifest are
written but the commit waits; the command exits with code `3`.

The default caps are 100 MiB per file and 500 MiB per collect operation.
`-Force` bypasses both; use it only with explicit user approval, and prefer a
`datasets` mount for large data.

Each manifest entry records:

```json
{
  "id": "62b13a507422",
  "source": "notes/research.md",
  "destination": ".devkit/private/collected/research.md",
  "kind": "file",
  "linkType": "file",
  "sha256": "<64 lowercase hex characters>",
  "size": 5,
  "collectedAt": "2026-12-07T10:31:09.0000000Z",
  "status": "linked",
  "prunedAt": "",
  "restoredAt": ""
}
```

The manifest schema is `3`; schemas 1 and 2 are still read, and the next
inventory scan or collection writes schema 3. The same file also contains the
unified inventory of private inputs and local-only metadata; see
`docs/INVENTORY.md`. `kind` is `file` or `directory`; `linkType` is `file` or
`entry-folder`. `status` is:

| Status | Meaning |
|---|---|
| `linked` | The collected copy exists and the original path is linked to it |
| `collected` | An older copy-only entry; the source file still exists separately |
| `pruned` | The original link or source was removed; the private copy remains |
| `restored` | The original path was copied back from the private store |

`prune` requires `-Approve`; without it the command exits with code `3`. It
re-hashes the committed copy, verifies that Git tracks it and that it is clean,
then re-hashes the source and removes the source link (or the source file for a
`collected` entry). A tracked or changed source is refused with code `4`. The
committed private copy remains. Use `-PrivateAll` to select every prunable
entry.

`restore` requires `-Approve`; without it the command exits with code `3`. It
copies a pruned entry back to its original path, verifies the hash and refuses
to overwrite an existing source with code `4`. The private store copy remains
and the entry becomes `restored`.

`verify` checks every manifest entry or one `-PrivateId`. It compares the stored
hash with the private copy and with the original path according to the entry
status. `list` prints the id, status, size and source for each entry.

Never use `-Force` or recursive deletion outside these commands. Never copy
secrets, credentials, raw uploads or restricted data into `.devkit/`.

## Threat notes

- A link is not an access-control boundary. Use filesystem ACLs or OS accounts
  for real isolation.
- An agent can read a private document if the tool permissions allow it. Denying
  edits does not prevent disclosure.
- Do not put restricted data in a prompt, fixture, log or model context.
- The engine does not scan private data for malware or personal information.
- Removing `.devkit/` removes the links, generated files and any data stored
  under `.devkit/private/`. It does not remove external dataset mounts or
  private sources kept outside the project.
