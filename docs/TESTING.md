# Testing how-to

> Type: How-to | Status: Implemented | Verified against: 85e04d8

## Goal and when to use this

Run the right verification for a change to `devkit-core`, and add tests for a
new behaviour. The suite table lives in `tests/README.md`; this file is the
working procedure.

## Prerequisites

- PowerShell 7+ (`pwsh`) for the standard run; Windows PowerShell 5.1 checks
  are added for compatibility work and before a release (evidence:
  `README.md` Development).
- A clean checkout of this repository; no runtime installation needed — the
  suite builds and extracts the real package (evidence: `README.md`
  Development).
- `tests/README.md` open for the suite-to-change mapping.

## Steps

1. Pick the suite that matches the change from the table in
   `tests/README.md` — for example `Static` for docs, help or templates;
   `Private` for collect/prune/restore; `Sync` for workspace operations.
2. Run it while iterating:

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite Static
   ```

3. For a new behaviour, add a case to the matching `tests/cases/NN-<area>.ps1`
   file using the suite's fixture helpers; the suite creates disposable
   fixtures under the system temporary directory and removes them afterwards
   (evidence: `docs/README.md` Verification).
4. Before finishing, run the full suite:

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File tests\Test-DevKitCore.ps1 -Suite All
   ```

5. For PowerShell-compatibility changes or a release, repeat the full run
   under Windows PowerShell 5.1 (evidence: `README.md` Development).

## Verify it worked

The runner prints one line per check and a final `PASSED: <n> checks.`
summary; a non-zero exit code with `FAILED: 1 of <n> checks failed.` names the
failing check (evidence: the suite output format).

Add `-KeepTestWorkspace` to keep the fixtures for inspection (evidence:
`docs/README.md`).

## Troubleshooting

- A docs or template check fails: the check name matches one assertion in
  `tests/cases/09-static.ps1`; fix the content, not the assertion.
- The package build fails: run `src\Core\Build-Package.ps1` alone and compare
  against the payload parity rules in `src/Core/README.md`.
- Flaky Git behaviour: the suite uses local bare repositories and makes no
  network calls; confirm nothing in the change touches remote configuration
  (evidence: `README.md` Development).

## Notes

- No mocks are used: the suite exercises the real built package.
- Never reproduce engine defects against a live project; the fixtures are the
  reproduction surface.
