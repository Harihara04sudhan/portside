# Contributing to Portside

Thanks for helping. Bug reports, new server recognisers and fixes are all welcome.

## Ground rules

- `main` is protected. Every change goes through a pull request, and a maintainer reviews it before it merges. Direct pushes to `main` are blocked.
- CI must pass: it builds the package, runs the tests, builds the app bundle and runs the CLI. A second job repeats that with Xcode 16.0, the oldest Xcode that `Package.swift` allows, so every change must still compile with Swift 6.0. A third repeats it with the newest Xcode on GitHub's runners. A fourth builds the app bundle and runs the CLI with the Command Line Tools alone, for Xcode 16, Xcode 26 and Xcode 27, without the tests.
- Keep pull requests small and focused on one change. A short description of what changed and why is enough.
- Portside makes no network requests and must stay that way. Pull requests that add telemetry, update checks or any outbound connection will not be merged.
- No new dependencies without discussing it in an issue first. The project builds with Apple's developer tools alone.

## Getting started

You need Xcode 16 or later. On macOS 14, Xcode 16 needs macOS 14.5 or later. Without Xcode, the Command Line Tools for Xcode 16, 26 or 27 can build Portside, and two of them can also run its tests:

- The Command Line Tools for Xcode 16 build Portside and pass `make test`.
- The ones for Xcode 26 build Portside, but not its tests: `swift test` stops at `no such module 'Testing'`, so `make test` needs Xcode there.
- The ones for Xcode 27 build the app only against the macOS 26 SDK they also carry, because only Xcode has the plugin behind SwiftUI's `@State` macro in the macOS 27 SDK. Set `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk` when you build with them, and `make test` passes as well.

This was last checked with the Command Line Tools 16.4, 26.6 and 27.3 on GitHub's runners.

```sh
git clone https://github.com/Harihara04sudhan/portside.git
cd portside
make test       # swift test
make app        # build.noindex/Portside.app
make run        # build and open the app
swift run portside --exposed
```

## How the code is laid out

| Path | What it holds |
|---|---|
| `Sources/PortCore` | Pure rules with no system calls: address scope, the catalog of servers, classification, risk, project lookup, netstat parsing, filtering and formatting. |
| `Sources/PortProbe` | Reads the machine: libproc for sockets and processes, netstat for processes libproc may not read, and the guarded stop. |
| `Sources/PortsideCLI` | The `portside` command. |
| `Sources/PortsideApp` | The SwiftUI menu bar app. |
| `Tests/PortCoreTests` | Unit tests with plain values. |
| `Tests/PortProbeTests` | Tests against real loopback sockets and a real child process. |
| `Tests/PortsideAppTests` | Layout tests of the menu bar panel. |

## Teaching Portside about a new server

Most contributions are a new entry in `Sources/PortCore/Catalog.swift`:

- A **framework** (a dev server started from a project) is recognised by words in its command line. Add a `Framework` with its label, the words that identify it, and the exact flag or setting that makes it listen on `127.0.0.1` only.
- A **service** (a database, model server or similar) is recognised by its process name. Add a `Service` with a risk level for when it is reachable from the network, one sentence on why, and the fix.

Then add a test case to `Tests/PortCoreTests/CoreTests.swift`, usually one more line in `recognisesFrameworks`. Risk levels follow one rule: `high` when an exposed instance gives away code execution or data by default, `warning` when it is reachable but has some protection, `notice` when it is expected or harmless.

## Style

- Follow the existing code: Swift 6 language mode, no force unwraps outside tests and fixed regexes, doc comments that say why rather than what.
- User-facing text is plain and specific. Say what is wrong and what to type to fix it.
- Screenshots in `docs/` are drawn from invented sample data with `make snapshot`. Never commit a screenshot of a real machine.

## Reporting bugs

Open an issue with your macOS version, what you expected and what you saw. Output of `portside --json` for the affected port helps, but check it first: it contains command lines and folder paths from your machine.

Security problems go through the process in [SECURITY.md](SECURITY.md), not public issues.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
