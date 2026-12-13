# Contributing

Bug reports and pull requests are welcome at
[github.com/emirkanacar/flutter_inappwebview](https://github.com/emirkanacar/flutter_inappwebview).
For a bug report, include the details listed in
[Troubleshooting](troubleshooting.md#reporting-a-bug).

Before you change code, read:

- [`AGENTS.md`](https://github.com/emirkanacar/flutter_inappwebview/blob/master/AGENTS.md):
  package layout, compatibility rules, and the review checklist.
- [`docs/development.md`](https://github.com/emirkanacar/flutter_inappwebview/blob/master/docs/development.md):
  setup, commands, tests, and the documentation site.

The short version, from the repository root:

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
```

The repository is developed on Flutter 3.50.3. FVM is optional: `.fvmrc`
pins that version, so with FVM run `fvm use` once and prefix the commands
with `fvm`.

Native changes also need a build of the platform's example app, and
keyboard, fullscreen, or renderer changes need a real device.

Guides for app developers go in `documentation/`. Engineering records
(issue triage, validation status, plans) go in `docs/`.
