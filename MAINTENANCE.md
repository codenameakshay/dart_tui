# Maintenance

This page says how dart_tui is maintained. It describes what the repository
shows on 23 December 2026, at version 3.7.0. A **TODO** marks a promise that only
the maintainer can make.

## Versions

dart_tui follows [semantic versioning](https://semver.org):

- A major version (4.0.0) can break your code.
- A minor version (3.8.0) adds features.
- A patch version (3.7.1) fixes bugs.

The [changelog](CHANGELOG.md) has a "Breaking changes" section for each version
that has them. Versions 2.0.0 and 3.0.0 have one, with migration notes.

There is one past exception. Version 1.2.0 on pub.dev included the breaking
changes that the changelog lists under 1.1.0. Version 1.1.0 was not published on
its own.

## Dart SDK

- The package supports Dart 3.5.0 and later, below 4.0.0. See
  [pubspec.yaml](pubspec.yaml).
- Every release so far has had the same lowest version.
- CI tests Dart 3.5.4 and the current stable version.
- Work on the package itself needs Dart 3.11 or later. See the
  [README](README.md#prerequisites).

TODO (maintainer): say which kind of release can raise the lowest Dart version.

## Platforms

| Platform | What is checked |
|---|---|
| Linux | Unit tests, and tests in a pseudo-terminal, in CI |
| macOS | Unit tests, and tests in a pseudo-terminal, in CI. Version 3.0.0 also had a [longer check in pseudo-terminals](docs/quality/2026-10-17-macos-3.0.0-validation.md) |
| Windows | Unit tests, and tests in a real console (ConPTY), in CI. In December 2026, the main tests also passed in Windows Terminal and in the classic console, on Windows 11. Windows 10 is not tested |

pub.dev also lists Android and iOS, because the package does not limit its
platforms. CI does not test them.

## What CI checks

[CI](.github/workflows/ci.yml) runs on every pull request and on every push to
`main`.

| Check | Where |
|---|---|
| Static analysis and unit tests | Linux, macOS, Windows |
| Formatting | Linux, macOS |
| At least 90% line coverage of `lib/` | Linux, macOS |
| Pseudo-terminal tests of the examples and the runtime | Linux, macOS |
| Pseudo-terminal tests of `dart_tui dev` and `dart_tui devtools` | Linux |
| Console tests: keys, resizing, prompts, `dart_tui create`, `dev` and `devtools`, on Dart 3.5.4 and stable | Windows |
| Projects made by `dart_tui create`: analyze and test | Linux |
| Analysis and tests on Dart 3.5.4 | Linux |
| The example app [pubgrade](apps/pubgrade): analyze and test | Linux, macOS, Windows |
| Dart code in the READMEs, the website and the API docs, and `dart doc` without warnings | Linux |
| Recording scripts, and lint, tests and build of the website | Linux |

The coverage number leaves out code marked `coverage:ignore`. That includes the
Windows and POSIX terminal code.

## Releases

There is no fixed schedule. These are the dates on pub.dev:

| Version | Published (2026, UTC) | Days since the one before |
|---|---|---|
| 1.0.0 and 1.0.0+1 | 22 March | |
| 1.2.0 | 14 April | 23 |
| 1.3.0 | 1 July | 78 |
| 1.4.0 | 14 July | 13 |
| 2.0.0 | 8 August | 25 |
| 2.1.0 | 10 September | 33 |
| 3.0.0 | 17 October | 37 |
| 3.1.0 | 18 November | 32 |
| 3.1.1 and 3.2.0 | 19 November | 1 |
| 3.3.0 | 26 November | 7 |
| 3.6.0 | 23 December | 27 |
| 3.7.0 | 23 December | 0 |

That is 14 releases in nine months. The gaps ran from the same day to 78 days.
Versions 3.4.0 and 3.5.0 are in the git history, but were not published on their
own.

## Which versions get fixes

So far, every fix has shipped in a new version. The repository has no
maintenance branches for older major versions.

TODO (maintainer): say how long an older major version gets fixes, or that only
the latest version does.

## Questions and bugs

Use [GitHub issues](https://github.com/codenameakshay/dart_tui/issues). Eight
issues were opened up to 22 December 2026, and all eight are closed. They took
between 1 and 83 days to close. This is a record, not a promise.

TODO (maintainer): say how soon a new issue gets a first reply.

## Security reports

There is no private way to report a security problem yet. The repository has no
`SECURITY.md`, and GitHub's private vulnerability reporting is off. GitHub issues
are public.

TODO (maintainer): turn on
[private vulnerability reporting](https://docs.github.com/en/code-security/security-advisories/working-with-repository-security-advisories/configuring-private-vulnerability-reporting-for-a-repository)
or add a security contact, then link it here with a response time.
