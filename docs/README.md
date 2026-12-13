# Engineering docs

Records for maintainers of `flutter_inappwebview_forge`. Guides for app
developers are in [`documentation/`](../documentation/README.md).

## Working on the code

- [Project overview](project-overview.md): packages, versions, toolchains,
  and platform boundaries.
- [Development guide](development.md): setup, code generation, tests, native
  builds, the documentation site, and releases.
- [Issue resolution workflow](issue-resolution-workflow.md): the steps for
  fixing an issue.
- [Windows runtime test plan](windows-runtime-test-plan.md): Windows runtime
  gates and their pass criteria.

## Status records

- [Known issues](known-issues.md): the detailed record for each issue (root
  cause, fix, evidence, remaining gaps). The files below link to it.
- [Issue and PR resolution log](issue-pr-resolution-log.md): status of
  upstream issues and pull requests (exports in `source-data/`).
- [Open work plan](open-work-plan.md): unresolved work and priorities.
- [Runtime validation pending](runtime-validation-pending.md): fixes that
  still need device, provider, or browser validation.

## Plans

- [Deprecated API migration plan](deprecated-api-migration-plan.md): when the
  deprecated shims can be removed. The user-facing mapping is
  [Deprecated APIs](../documentation/deprecated-api.md).
- [Performance and WebView upgrade plan](performance-and-webview-upgrade-plan.md):
  startup, channel pressure, lifecycle, and dependency work.

## Rules

- Record each fact once: detail in `known-issues.md`, short linked status
  entries elsewhere.
- Take versions and requirements from `pubspec.yaml`, podspecs, Gradle files,
  and native manifests.
- Record device and runtime validation separately from source or static-test
  validation.
- An upstream issue state in an export is historical metadata, not local
  status.
