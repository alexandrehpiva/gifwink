# Contributing

Thanks for taking the time. A few notes keep things smooth.

## Setup

You need macOS 14 or later and a Swift 6 toolchain. Then:

```sh
make install-hooks   # commit message check, lint and tests before each commit
make test
make lint
```

## Guidelines

- Keep pull requests focused. One change, with tests when it is logic.
- Code, identifiers and comments are in English. Comments explain why, not what.
- User-visible text goes into the locale files, never into the UI code. A test scans for literals.
- Tests are written as Given, When, Then in the test name and use Swift Testing. Tests that touch preferences use a throwaway defaults suite.
- Commit messages follow Conventional Commits, for example `fix(encoder): clamp the frame delay`.
- Do not add third-party dependencies without opening an issue first. The project stays free of GPL and AGPL code so it can keep the MIT license.

## Adding a language

See the Languages section of the README.

## Manual checks

Capture, overlay and popup behavior needs a real screen. The steps are in [docs/manual-test-plan.md](docs/manual-test-plan.md).
