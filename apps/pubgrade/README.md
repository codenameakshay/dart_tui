# pubgrade

**See what an upgrade changes before you take it, and undo it with one key when
it breaks something.** For Dart and Flutter projects.

![pubgrade: read the changelog of a breaking upgrade, apply it, see the tests fail, roll back, and take the safe upgrades](https://raw.githubusercontent.com/codenameakshay/dart_tui/main/website/public/gifs/pubgrade.gif)

```sh
dart pub global activate pubgrade
```

Run `pubgrade` in the folder with your `pubspec.yaml`. Three keys are enough:

| | |
| --- | --- |
| `space` | select a package |
| `c` | read what changed between your version and the new one |
| `enter` | see the diff, and `enter` again to apply it |

In this screen, no file changes before the second `enter`. The flags `--safe`,
`--all` and `--package` apply at once and do not ask: add `--dry-run` to see the
diff only. When `pub get` or your tests fail,
`r` puts every file back, byte for byte. `?` shows help.

It is built with [dart_tui](https://pub.dev/packages/dart_tui) and is also its
largest example app.

## All keys

| Key | What it does |
| --- | --- |
| `↑` `↓`, `pgup` `pgdn`, `g` `G` | move |
| `space` | select a package |
| `a` | select all, or none (pinned and held back packages stay out) |
| `b` | select only non-breaking upgrades |
| `c` | what changed between the version you use and the target |
| `t` | change the target: compatible, resolvable or latest |
| `/` | filter; `a` and `b` then mean the packages on show |
| `enter` | review the diff, then apply it |
| `ctrl+c` | stop, and roll back if files were changed |

`ctrl+c` ends pub and your tests at once, so tests cannot clean up temporary
files or containers.

In the review, `t` turns the test run on or off, and `c` opens the changelogs
of the selected packages, the breaking ones first.

In a changelog, `n` goes to the next breaking change, `tab` to the next package,
and `esc` back.

**Breaking** means what it means to pub: a new major version, or a new minor
version of a 0.x package.

**Targets**

- *compatible*: the newest version within your constraints of today. `b` and
  `--safe` use only this one, because these versions always work together.
- *resolvable*: the newest version that works with your other packages and your
  SDK. This is the default.
- *latest*: the newest version there is, even when pub says it cannot work.

**Pinned** packages, such as `foo: 1.2.3`, are only upgraded when you select
them one by one. The comment on the same line shows up in the details.

## Changelogs

`c` shows only the versions between the one you use and the target, newest
first. A `!` marks a version that is breaking by its number, and a line that
says so. No mark is no proof: a changelog can leave a breaking change out.

The changelog comes from the package itself. When the new version is not in
pub's cache yet, pubgrade runs `dart pub cache add` for it: that is the archive
the upgrade needs anyway, and it works with private servers and their tokens.
It happens only when you press `c`, and your project does not change. `esc`
stops it, and it gives up after a minute. A version that is in the cache also
works offline.

When the headings have no version numbers, you see the whole file. When there is
no changelog, you get a link.

## In CI, scripts and AI agents

Without a terminal, or with `--all`, `--safe`, `--package`, `--dry-run` or
`--json`, pubgrade asks nothing. Without a flag that says what to upgrade, it
prints a report and changes nothing.

```sh
pubgrade --json                       # what can be upgraded?
pubgrade --safe --dry-run             # the diff, and nothing else
pubgrade --safe --test                # upgrade, test, roll back on failure
pubgrade -p http -p lints@latest      # only these packages
pubgrade changelog http --json        # what changed since the version in use?
```

| Flag | Meaning |
| --- | --- |
| `-a`, `--all` | everything that can be upgraded, except pinned packages |
| `-s`, `--safe` | within the constraints of today, and nothing breaking |
| `-p`, `--package name[@target]` | one package; can be repeated |
| `-x`, `--exclude name` | leave a package out |
| `--latest` | use the latest versions |
| `-n`, `--dry-run` | show the diff and change nothing |
| `-t`, `--test` | run the tests after `pub get` |
| `--no-rollback` | keep the changes when something fails |
| `--json` | one JSON object on stdout |
| `--plain` | on a terminal: ask line by line, without the full screen |
| `-C`, `--directory dir` | the project folder |

The JSON has a `status`: `report`, `dry-run`, `nothing`, `upgraded`,
`rolled-back`, `failed`, `cancelled` or `error`; for `pubgrade changelog` it is
`changelog`, `cancelled` or `error`.

| Exit code | Meaning |
| --- | --- |
| 0 | done, or nothing to do |
| 1 | `pub get` or the tests failed; the files were restored |
| 2 | `pub get` or the tests failed; the changes were kept (`--no-rollback`, or `k` on the failure screen) |
| 64 | wrong flags, or a package that has no such upgrade |
| 65 | a `pubspec.yaml` cannot be read or edited safely |
| 66 | no `pubspec.yaml` |
| 69 | `pub outdated` or a download failed (often: no network), or `dart` or `flutter` is missing |
| 74 | a file could not be read or written |
| 75 | an earlier upgrade did not finish, another one is running, or a file changed in between |
| 129, 130, 143 | stopped by a closed terminal, Ctrl+C or SIGTERM; the files were restored |

## What it does to your files

- It changes only the text of the constraints. Comments, quotes, spacing, line
  endings and the end of the file stay as they are. After an edit it reads the
  result again, and stops when anything else would change.
- A constraint keeps its style: `^1.0.0` becomes `^2.0.0`, an exact version
  stays exact, `any` stays `any`, and a range gets a new upper bound.
- Before it writes, it copies `pubspec.yaml`, `pubspec.lock`, pub's files in
  `.dart_tool`, and for Flutter the generated plugin registrants to
  `.dart_tool/pubgrade/`. A rollback restores them byte for byte and removes
  the ones that did not exist.
- When it is killed in the middle, the next run offers to restore the files.
  `pubgrade restore` does it too, and `pubgrade restore --discard` keeps the
  files as they are.
- After an upgrade that worked, the backup is gone. Use git to go back then.
- It never writes to git. It only warns about uncommitted changes.

In a pub workspace it upgrades the workspace as a whole, from whichever member
you start it, and changes every `pubspec.yaml` that declares a package.

For a Flutter project it runs `flutter pub`, with the SDK in
`.fvm/flutter_sdk` when there is one. When `.fvmrc` asks for a version and
`.fvm/flutter_sdk` is missing, it says so and uses the `flutter` on your PATH.

## Not upgraded

Path, git and SDK dependencies, and packages in `dependency_overrides` or
`pubspec_overrides.yaml`. pubgrade lists them with the reason. The same goes
for a constraint behind a YAML anchor or in a block scalar. A lockfile in
`example/` is left alone.

`flutter clean` deletes `.dart_tool`, so restore an unfinished upgrade before
you run it.

## Develop

The source lives in
[apps/pubgrade](https://github.com/codenameakshay/dart_tui/tree/main/apps/pubgrade)
in the dart_tui repository. In that checkout, `pubspec_overrides.yaml` makes
pubgrade use the local dart_tui instead of the one on pub.dev, and
`tool/pty_test.py` runs the terminal tests. Both are left out of the pub.dev
package.

```sh
dart pub get
dart test                  # includes the real `dart pub` against a local server
python3 tool/pty_test.py   # in a pseudo-terminal; macOS and Linux (repository only)
```

`DART_TUI_UPDATE_GOLDENS=1 dart test test/tui_test.dart` updates the screens in
`test/goldens/`.
