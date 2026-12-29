# Development how-to

> Type: How-to | Status: Implemented | Verified against: 85e04d8

## Goal and when to use this

Work on the `devkit-core` engine itself: build the package, extend the code
and keep the documentation contract green. First-time engine installation for
*using* DevKit is the getting-started tutorial's topic, not this file.

## Prerequisites

- PowerShell 7+ (`pwsh`); Windows PowerShell 5.1 available for compatibility
  checks (evidence: `README.md` Development).
- Git; the test suite uses local bare repositories only (evidence:
  `tests/README.md`).
- The role model in mind: this checkout is a **core checkout**; runtime
  commands are refused here (evidence: `README.md`, `docs/ARCHITECTURE.md`
  Roles).

## Steps

1. Build the package:

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File src\Core\Build-Package.ps1
   ```

   This writes `build/devkit-<version>.rms` and verifies zip parity between
   the payload and the manifests (evidence: `src/Core/README.md`,
   `CHANGELOG.md`).

2. Make the change in the layer that owns it, following
   `docs/STRUCTURE.md` dependency rules.

3. Run the matching suite while iterating and the full suite before finishing
   (procedure in `docs/TESTING.md`).

4. Update `CHANGELOG.md` and the affected documents with every behaviour
   change (repository convention; evidence: `CHANGELOG.md` structure).

5. Add or update tests for the new behaviour in the suite named by
   `tests/README.md`.

## Verify it worked

`tests\Test-DevKitCore.ps1 -Suite All` prints `PASSED: <n> checks.`; the
built package exists under `build/` and the version in `src/DevKit.psd1`
matches `VERSION` (evidence: `Package` suite).

## Troubleshooting

- Runtime command refused in this checkout: expected — build the package and
  run the extracted runtime, or install it (evidence: `README.md`).
- Doc checks fail after renaming something: document names are pinned by
  `tests/cases/09-static.ps1`; never rename existing documents, update
  content instead.
- Version mismatch errors: bump `VERSION` and `src/DevKit.psd1` together and
  rebuild (evidence: `Package` suite).

## Notes

- Commits, tags and pushes are the maintainer's explicit decisions; the
  engine tree carries no automation for them.
- Keep the always-loaded agent templates within their character budgets — the
  suite enforces them (evidence: `tests/cases/09-static.ps1` budget checks).
