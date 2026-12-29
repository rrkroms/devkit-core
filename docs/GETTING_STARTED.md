# Getting started tutorial

> Type: Tutorial | Status: Implemented | Verified against: 85e04d8

## What you will see

You will turn a plain folder into a validated DevKit project: install the
engine, create its `.devkit/` workspace, generate the agent layer and pass
validation. The expected result of the last step is a `devkit validate` run
that exits `0`.

## Before you start

- Windows with PowerShell 5.1 or 7+ (evidence: `README.md`).
- Git installed; every project gets a private `.devkit` Git repository
  (evidence: `README.md`).
- The engine installed as a ROMS runtime package. From a built package file:

  ```powershell
  roms install .\build\devkit-0.4.0-alpha.1.rms
  ```

  The package installs to `C:\roms\devkit` and creates the `devkit` shim
  under `C:\roms\bin` (evidence: `README.md` Install). A core checkout of
  this repository is not a runtime and refuses these commands (evidence:
  `README.md`).

## Steps

1. Confirm the runtime:

   ```powershell
   devkit version
   ```

   The expected output is the installed engine version, for example
   `0.4.0-alpha.1`.

2. Create the project workspace:

   ```powershell
   devkit init -Path C:\dev\my-project -WorkspaceKind plain
   ```

   `init` writes a schema 2 `.devkit/config.json`, the project profile and
   the initial `.devkit` Git commit; the parent project excludes `/.devkit`
   through `.git/info/exclude` (evidence: `README.md` Quick start).

3. Edit the generated configuration:

   Open `C:\dev\my-project\.devkit\config.json` and, if needed,
   `.devkit\profile\AGENTS.md`, and adjust project identity and agent
   settings (evidence: `README.md` Quick start comment).

4. Generate the project layer:

   ```powershell
   devkit setup -Path C:\dev\my-project
   ```

   `setup` generates links, agents, task context and tool config from the
   config and templates (evidence: `docs/COMMANDS.md`).

5. Validate the project:

   ```powershell
   devkit validate -Path C:\dev\my-project
   ```

   The expected result is exit code `0` with no violations printed.

## What you achieved

- A project with one `.devkit/` workspace using the installed system engine.
- A generated `project-devkit` agent with lean always-loaded context and
  on-demand task procedures (evidence: `README.md`, `docs/ARCHITECTURE.md`).
- A private Git repository holding the workspace, validated green.

Next steps: engine modes and placeholders in `docs/CONFIGURATION.md`; private
inputs in `docs/PRIVATE-DATA.md`; the full command surface in
`docs/COMMANDS.md`.
