# DevKit reports

Load this file for report creation, listing or sending.

Reports always start as local files in `.devkit/reports/`. Create one with the
engine:

```powershell
devkit report -Path <project> -ReportKind capability-gap `
  -ReportCommand git -ReportExitCode 4 `
  -ReportReasonCode <gateway-code> -ReportCounts checks=1
```

For a portable project, use `<project>\.devkit\engine\devkit.ps1` instead of
`devkit`.

A report contains only engine metadata, command tokens, exit codes, reason codes
and numeric counts. Never add paths, project names, repository names, URLs,
secrets, file contents or free-form text. List local reports with
`-ReportAction list`.

## Send

Send a report only when the user asks. `devkit report -ReportAction send`
requires `-Approve` and has two targets:

- `-SendTarget local` copies the report to the configured local target
  (`maintainer.reportTarget`, or `<maintainer.coreRepository>/reports/inbox`),
  verifies the SHA-256 hash and prints the destination.
- `-SendTarget remote` uses `maintainer.reportRemote` (or an http(s)
  `maintainer.reportTarget`). When the target is still the packaged DevKit
  default, `gh` is installed and authenticated, and the user approved, it posts
  the sanitized `.issue.md` body with `gh issue create` and prints the issue URL.
  An overridden target or a missing or failing `gh` writes the body next to the
  report and prints the URL for manual submission instead.

If no target is configured, ask the user for the `devkit-core` checkout path or
issue URL, save it in `.devkit/config.json` (`maintainer.coreRepository`,
`maintainer.reportTarget` or `maintainer.reportRemote`), run `devkit setup`, and
commit the config through the gateway.

Never post, upload, paste or copy a report to a remote service without asking.
