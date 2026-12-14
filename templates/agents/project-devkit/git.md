# DevKit Git gateway

Load this file for any task that reads or changes `.devkit` Git state: status,
diff, log, add, commit, branch, tag, remote, recovery or cleanup.

## Repository

`.devkit/` is its own Git repository. It is excluded from the parent project and
is never a submodule. It tracks config, profile, private data, local reports and
the DevKit `.gitignore`. It ignores `engine/`, `generated/`, `mounts/`,
`skills/*/`, `state.json`, `config.local.json`, `backups/` and `reports/git.log`.

All operations go through the gateway. Never run raw `git` against `.devkit`,
never use `-C` or `--git-dir` to leave it, and never operate on a product
repository.

## Entry points

System runtime:

```powershell
devkit git -Path <project> -GitArgumentsJson '<json>'
```

Portable engine:

```powershell
<project>\.devkit\engine\devkit-git.ps1 --devkit-project <project> <arguments>
<project>\.devkit\engine\devkit.ps1 git -Path <project> -GitArgumentsJson '<json>'
```

`devkit-git.ps1` is not on `PATH`; use the full runtime or portable path.

## Modes

- `manual`: do not run writes. Show the exact command and let the user run it.
- `ask`: reads run immediately; writes, remote operations and destructive
  operations need explicit approval.
- `auto`: routine writes run without a prompt; destructive, remote, credential
  and submodule operations still need approval.

`devkit git`, `devkit update` and `devkit skills -SkillAction add|remove` follow
`git.mode`. `update` and `skills` take no `-Approve` flag.

## Approval and exit codes

Approval is one action at a time. Rerun the exact command with `-Approve`
(`devkit git ...`) or `--devkit-approve` (`devkit-git.ps1`) only after the user
agrees.

- Exit `3`: approval is required.
- Exit `4`: DevKit refused a safety or policy rule.

Never bypass a denial, never use `-Force` or `--force`, and never change the Git
mode to avoid a prompt. Always ask before pushing, pulling, fetching, changing a
remote, resetting, cleaning, restoring, rebasing, merging, cherry-picking,
reverting, deleting a branch or tag, amending a commit, any `--force`, a
submodule command or a credential change.

## After a write

Run the status form again:

```powershell
devkit git -Path <project> -GitArgumentsJson '["status"]'
```

Summarize the result. Commit completed work with a clear message. Never commit
`engine/`, `generated/`, `mounts/`, `state.json`, `config.local.json`,
`backups/` or `reports/git.log`; the repository `.gitignore` already excludes
them. Installed skill content under `skills/*/` is ignored; `skills/lock.json`
is kept for the user to review and commit.
