## 0.1.0 - 2026-12-28

The first release.

- Pick upgrades in a full-screen list, read what changed between your version
  and the new one, and see the diff before any file changes.
- Run `pub get` and your tests after the upgrade. When they fail, one key puts
  every file back.
- `--safe`, `--all`, `--package`, `--dry-run` and `--json` for scripts and CI.
- `pubgrade changelog <package>` prints what changed since the version you use.
- `pubgrade restore` puts the files back after an upgrade that was killed.
- Works with Dart and Flutter projects and with pub workspaces.
