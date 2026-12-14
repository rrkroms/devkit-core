# DevKit private data

Load this file for collect, verify, prune, restore, list, private docs, datasets
or secret references.

## Rules

- Never collect or prune tracked or dirty files.
- Never collect credentials, raw uploads or restricted data.
- Collection moves accepted data into `.devkit/private`, verifies the SHA-256
  hash, links the original path back, records the manifest entry and commits
  through the gateway.
- A file becomes a file link; a directory becomes one entry-folder junction.
  Rollback restores the source if a link or local exclude fails.
- Never delete first.
- Private docs are exposed through the configured link and are read-only by
  default. Private datasets are external mounts and are read-only unless the
  config grants write access. Secret entries are environment-variable names
  only.
- Never copy private data into public repositories, fixtures, prompts or
  commits. Never print a secret value.
- Never add private paths to a tracked `.gitignore`. Local exclusions belong in
  `.git/info/exclude`, which DevKit manages.
- If a private path is missing, report it. Do not create a replacement with
  placeholder or fabricated data.

## Collect

Ask the user which file or directory to collect, then run:

```powershell
devkit private -Path <project> -PrivateAction collect `
  -PrivateSource <path> [-PrivateDestination <path>] -Approve
```

For a portable project, use `<project>\.devkit\engine\devkit.ps1` instead of
`devkit`. Without `-Approve`, the move, link and manifest are written but the
commit waits; review it and rerun with `-Approve`.

Show the manifest entry id, source, destination and hash.

## Prune

`devkit private -PrivateAction prune` is a separate user decision. Run it with
`-PrivateId <id>` or `-PrivateAll` and `-Approve` only after the copy is
committed and the user agrees. It re-hashes the copy, verifies it is tracked and
clean, then removes the source-path link and keeps the committed private copy.

## Restore, verify and list

- `devkit private -PrivateAction restore -PrivateId <id> -Approve` copies the
  committed entry back and refuses to overwrite an existing source.
- `devkit private -PrivateAction verify` checks every manifest entry.
- `devkit private -PrivateAction list` shows the collected entries.
- `-PrivateAll` selects every collected entry for prune.
- The per-file and per-operation size caps can be bypassed with `-Force` only
  after the user explicitly approves the larger move.
