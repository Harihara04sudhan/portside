# Portside

A menu bar app and command line tool that shows every server listening on your Mac: which project started it, how long it has run, and whether anyone else on your Wi-Fi can reach it.

[Download the latest release](https://github.com/Harihara04sudhan/portside/releases/latest) for macOS 14 or later, or see [Install](#install) for the command line tool and building from source.

<p align="center">
  <img src="docs/panel-dark.png" width="400" alt="Portside panel in dark mode: a Jupyter server flagged as reachable from the network, with the fix, above lists of dev servers, services and apps">
  <img src="docs/panel-light.png" width="400" alt="The same panel in light mode">
</p>

## Why

Three things go wrong with local servers on a Mac, and the system gives you no view of any of them:

- **"Port 3000 is already in use."** Something forgotten is holding it. Finding it means `lsof -iTCP -sTCP:LISTEN -nP`, reading pids, and guessing which `node` is which.
- **Forgotten servers.** A Vite server from yesterday, a Jupyter kernel from last week, each holding memory and a port.
- **Servers open to the whole network.** `vite --host`, `jupyter lab --ip=0.0.0.0`, `OLLAMA_HOST=0.0.0.0`, a Docker `-p 6379:6379` or a Redis with the default config listen on every interface. On a café, office or conference network, anyone nearby can open your dev site, run code in your notebook, use your models, or read your database. Most people never notice, because it works the same either way on their own machine.

Portside puts all of it one click away and tells you when something becomes reachable from the network.

## What it does

- Lists every listening TCP port, grouped into dev servers, services and tools, apps, and macOS. Each row shows the port, what is running (Vite, Next.js, Jupyter, PostgreSQL, Ollama and about 50 more are recognised from their command line), the project folder it was started from, its memory and its uptime.
- Flags anything bound to `0.0.0.0`, `::` or a network interface, ranks it (Redis, Ollama, Jupyter, MongoDB and remote desktop tools are high or warning, AirPlay and Handoff are expected notices), says why in one sentence, and gives the exact fix for that server, such as `next dev -H 127.0.0.1` or `bind 127.0.0.1 -::1`.
- Sends a notification when a server starts listening on the network, so a stray `--host` is caught the moment it happens. Ports you mean to share can be marked as expected.
- Type a port number to see who holds it, or "Port 3000 is free". Type a word to filter by framework, project or process. The arrow keys move through the list, and Return shows a row's details or opens a folded group.
- Open in the browser, copy the URL, show the project in Finder, open Terminal there, or copy a link that works from a phone on the same Wi-Fi.
- Stop a server with SIGTERM, and offer SIGKILL if it is still running three seconds later. Before any signal, Portside checks that the pid still belongs to the same process (by its start time), so a reused pid never takes down something else.
- Shows whether the macOS firewall is on.

## The command line

```sh
portside              # every listening port, riskiest first
portside 3000         # who is on port 3000, or "Port 3000 is free."
portside vite         # filter by framework, process, project or path
portside --exposed    # only what is reachable from the network
portside --json       # for scripts
portside stop 3000    # SIGTERM, with the same pid check (--force for SIGKILL)
```

`portside --exposed` exits with 1 when something reachable from the network is rated warning or high, so it can sit in a shell prompt hook, a pre-push hook or a `make` target.

```
PORT   REACH          RISK  WHAT                  PROJECT               PID     UP
8888   every network  HIGH  Jupyter               churn-model           4120    52m
3000   this Mac only  ok    Next.js               storefront            3977    2h 14m
5173   this Mac only  ok    Vite                  atlas-web             3981    2h 14m
5432   this Mac only  ok    PostgreSQL                                  812     2d 23h

Jupyter on 0.0.0.0 port 8888
  Jupyter runs code. Anyone on this network who gets past its token can run commands as you.
  What to do: Start it with `--ip=127.0.0.1`, or set `c.ServerApp.ip = "127.0.0.1"`.
```

## Install

Portside needs macOS 14 or later.

### Download

Get `Portside-0.1.1.zip` from the [latest release](https://github.com/Harihara04sudhan/portside/releases/latest), unzip it and move `Portside.app` to your Applications folder. The downloads are universal builds for Apple silicon and Intel.

Portside is signed ad hoc and is not notarized, because the project has no paid Apple developer account. macOS blocks a downloaded copy the first time you open it. You only have to get past that once:

- **macOS 15 and later:** open Portside and click Done on the warning (not Move to Trash). Then open System Settings, go to Privacy & Security, scroll down to the message about Portside and click Open Anyway. macOS then asks you to confirm once more and to enter your login password.
- **macOS 14:** in Finder, Control-click the app, choose Open, then click Open in the dialog.

If you are comfortable in Terminal, this clears the block instead:

```sh
xattr -dr com.apple.quarantine /Applications/Portside.app
```

The first time Portside runs, macOS asks whether it may send notifications. Allow them if you want to be told when a server becomes reachable from the network. Launch at Login is in the gear menu. Portside never checks for updates, because it makes no network requests, so watch this repository's releases to hear about new versions.

The command line tool is a separate download. Use `curl`, because a copy downloaded with a browser is blocked the same way as the app:

```sh
curl -LO https://github.com/Harihara04sudhan/portside/releases/download/v0.1.1/portside-cli-0.1.1.zip
mkdir -p ~/.local/bin
unzip -o portside-cli-0.1.1.zip -d ~/.local/bin
```

`~/.local/bin` is not on the default `PATH` on macOS. If your shell cannot find `portside`, add this line to `~/.zshrc` and open a new Terminal window:

```sh
export PATH="$HOME/.local/bin:$PATH"
```

### Build from source

This needs Xcode 16 or later, or the Command Line Tools for Xcode 16 or later (`xcode-select --install`). The Command Line Tools for Xcode 27 need one more step, described below. On macOS 14, Xcode 16 and its Command Line Tools need macOS 14.5 or later. Portside has no dependencies, and a copy you build yourself is not blocked by macOS.

```sh
git clone https://github.com/Harihara04sudhan/portside.git
cd portside
make install
```

This puts `Portside.app` in `~/Applications` and `portside` in `~/.local/bin` (see the note on `PATH` above). Use `make app` to build `build.noindex/Portside.app` without installing. `make test` runs the tests. It works with Xcode, and with the Command Line Tools for Xcode 16. With the ones for Xcode 26 it stops at `no such module 'Testing'`, so run the tests with Xcode there. With the ones for Xcode 27 it needs the same `SDKROOT` as `make install` below.

With the Command Line Tools for Xcode 27 and no Xcode, `make install` stops at `plugin for module 'SwiftUIMacros' not found`. SwiftUI's `@State` is a macro in the macOS 27 SDK, and only Xcode has the plugin for it. Those tools also carry the macOS 26 SDK, where `@State` needs no plugin, so build against that one:

```sh
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk make install
```

## How it works

- **Sockets and processes come straight from the kernel** through libproc, the same interface `lsof` uses: `proc_pidinfo` lists each process's file descriptors, `proc_pidfdinfo` reads the socket state, local address and port, `PROC_PIDVNODEPATHINFO` gives the working directory and `KERN_PROCARGS2` the command line. No admin rights are needed for your own processes, which is where dev servers live.
- **netstat fills the gaps.** macOS does not let one user read another user's file descriptors, so sockets of root daemons are invisible to libproc. `netstat -anv` still prints their pid and process name, and Portside merges those in without double counting.
- **Projects** are found by walking up from the working directory to the nearest `package.json`, `Cargo.toml`, `go.mod`, `pyproject.toml`, `.git` or similar, and named after `package.json` when there is one.
- **The rules live in `PortCore`**, a module with no system calls: how far an address reaches, how a command line maps to a framework, what risk a reachable server carries, and how to fix it. They are covered by unit tests with plain values. `PortProbe` is tested against real loopback sockets the tests open themselves.
- A scan takes a few milliseconds of libproc plus one netstat. The app scans every 2 seconds while its panel is open and every 8 seconds otherwise.

## Privacy

Portside makes no network requests. It does not phone home, check for updates or collect anything. Everything it shows is read from your own Mac and stays there.

## Limits

- TCP only. UDP listeners are not shown.
- Root daemons appear with their name and pid but without a command line, folder or memory, because macOS does not expose those to other users.
- A firewall that blocks incoming connections can make a reachable port safe in practice. Portside shows whether the macOS firewall is on, but rates each port on what it is bound to.
- "Open in browser" assumes plain HTTP on localhost, which is right for nearly every dev server but not for one that only speaks HTTPS.

## Contributing

Pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md); security reports go through [SECURITY.md](SECURITY.md).

## License

MIT. See [LICENSE](LICENSE).
