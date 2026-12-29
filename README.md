# Orbit

Orbit is a personal OS in one iOS app: a library of your machines and apps, mini-apps, widgets and an
Apple Watch app. Its four tabs are Library, Widgets, Apps and Search. Orbit ships no mini-apps of its own. Each mini-app is an Executor app (`Orbit · <Name>`)
that Orbit's AI or a coding agent builds and that the phone syncs from [Executor](https://executor.sh) and
runs offline. Complex apps go to a coding agent (T3 Code or OpenCode, chosen in Settings › Executor); without
an available agent, Orbit builds them itself (except edits that need server tools or own public files).
Mini-apps and shortcuts can be pinned to the Library; widget-only items can't be pinned. The Library can show the user's machines and their state
([where the data comes from](docs/fleet.md)).

## Targets and requirements

- `Orbit` (iOS app), `OrbitWidgets`, `OrbitWatch` (watchOS app, embedded in the iOS app) and
  `OrbitWatchWidgets`. `Shared/` is compiled into every target.
- iOS 27, watchOS 27, Xcode 27.1 or newer.

## Build

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen);
`Orbit.xcodeproj` is not checked in.

```sh
xcodegen generate
open Orbit.xcodeproj
```

To build under your own account, change the bundle ids and team in `project.yml`, the App Group and iCloud
container in `Shared/OrbitShared.swift` and the `*.entitlements` files, and `.github/orbit/app.json`.

## Test

The code without Apple frameworks (`Shared/`, `Orbit/AI`, `Orbit/Executor` and more) and the tests in
`OrbitTests/` build on Linux with the open Swift toolchain through `Package.swift`. The Xcode target
`OrbitTests` in `project.yml` holds only the tests that need Apple frameworks; `scripts/local-extended.sh test`
runs them on the local simulator (see below).

```sh
.github/orbit/linux-test.sh   # swift build and swift test in the swift:6.4.3 Docker image, as in CI
swift test                    # with a local Swift 6.4 toolchain
.github/orbit/checks.sh       # script tests, generated-file checks, ShellCheck, actionlint
scripts/local-terminal.sh     # the terminal (Orbit/Terminal) against a throwaway sshd and Rex server; not in CI
```

`scripts/local-terminal.sh` needs docker, sshd and rex. It prints the round trip it makes: create a session, type, cut the
connection, reconnect to the same session. It uses its own keys, port and socket and touches neither `~/.ssh` nor a running
Rex server. `--no-build` runs the tests as `linux-test.sh` built them last. How the terminal works: [docs/terminal.md](docs/terminal.md).

The packages Orbit uses have the same versions in `Package.swift` and `project.yml`; `Package.resolved` pins what they depend
on, and `xcodegen generate` copies it into the Xcode project. After a version change, run `linux-test.sh` and commit the file.

CI runs on GitHub: `orbit-checks.yml` runs these checks and the Swift logic tests on Linux for every PR and
`main`, and `orbit-ci.yml` builds and uploads to TestFlight from `main`, the only job on a macOS runner. When
GitHub allocates no macOS runner, the TestFlight run fails without a log; `orbit-ci-retry.yml` reruns the newest
run up to attempt 6 and then fails. After that, rerun it with `gh run rerun <run id> --failed`.

Everything that needs a simulator runs on a Linux machine with the scripts below:

- `scripts/local-simulator.sh` before a PR that touches the app, `project.yml` or a widget: it builds, checks
  the bundle and opens the Library.
- `scripts/local-widget-renders.sh DIR` after a change to a widget manifest, the renderer or the fixture data,
  to look at the PNGs.
- `scripts/local-extended.sh` after merges to `main` and before a PR that touches Apple-only code or
  `OrbitTests/` in `project.yml`: the Apple-only tests, the Library and the Watch app.

### Local simulator on Linux

`scripts/local-simulator.sh` runs the simulator smoke test on Linux with [simbox](https://github.com/anshpay/simbox)
and its x86sim engine. It generates the project, builds with x86sim's Xcode into the checkout's DerivedData
(incremental, never cleaned; see below), checks the bundle, boots an iPhone Duo (created on the first run), installs
and launches Orbit with the demo data and saves `build/local-simulator/iphone-duo.png`. The device stays
running for the next run; `--stop` shuts it down. The App Intents check of the Watch widgets is skipped
because x86sim extracts no metadata for them. x86sim runs Apple's SDK and runtimes outside macOS, which
Apple's license terms do not allow; use it at your own risk.

One-time setup:

1. Install simbox (the script takes `simbox` from `PATH`, else `~/code/simbox/.venv`; set `SIMBOX` for another path)
   and its engine. On the maintainer's machine the dotfiles' `ios-sim` package already puts `simbox`, `x86sim`
   and `ios-sim` on `PATH`:

   ```sh
   git clone https://github.com/anshpay/simbox ~/code/simbox
   python3 -m venv ~/code/simbox/.venv && ~/code/simbox/.venv/bin/pip install -e ~/code/simbox
   ~/code/simbox/.venv/bin/simbox engine install --backend x86sim
   ```

2. Let Darling create user namespaces: `kernel.apparmor_restrict_unprivileged_userns = 0` in
   `/etc/sysctl.d/60-x86sim-userns.conf`, then `sudo sysctl --system`.
3. Add swap if RAM is under 16 GB: a booted iPhone Duo uses about 3.5 GB, and the build beside it runs
   out of memory without swap.
4. Sign in with an Apple ID and get the SDK: `x86sim account login`, then `x86sim account download-xcode`
   (`x86sim` is the AppImage in `~/.local/share/simbox/engine/x86sim/current/`).
5. Fetch the iPhone Duo runtime: `x86sim runtime fetch 24B91016s`.
6. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) on `PATH`.

```sh
scripts/local-simulator.sh          # build, install, launch, screenshot
scripts/local-simulator.sh --stop   # the same, then shut the device down
```

`SIMBOX`, `X86SIM`, `XCODEGEN`, `DEVICE` (default `iphone-duo`), `DERIVED` and `OUT` override the paths.
The first boot of a new device takes about seven minutes; the first build about two.

`scripts/local-widget-renders.sh [DIR]` draws every manifest in `DIR` (default `docs/examples`, inside the
repository) for every widget family with the app's renderer (`OrbitWidgetRenders`) on the same iPhone Duo, at
@3x with the fixed data in `docs/fixtures/sample-data.json`, into `build/widget-renders` (or `OUT`) with a
`contact-sheet.png`, and prints which PNGs exist per manifest. Lock Screen PNGs show the vibrant mode
(luminance as white on black); `-fullColor` PNGs keep the colors. Logs go to `logs/` in the output directory.

`scripts/local-extended.sh` runs the extended simulator tests. Its steps
run in this order, alone or all at once, and write logs, `junit.xml` and screenshots to `build/local-extended`:

```sh
scripts/local-extended.sh          # all of the steps below, then a summary with their times
scripts/local-extended.sh build    # the app as above, plus OrbitTests built for testing
scripts/local-extended.sh test     # docs/data-bindings.json against the SDK's HealthKit types, then OrbitTests
scripts/local-extended.sh phone    # scripts/local-simulator.sh on the last build: the Library with the demo data
scripts/local-extended.sh watch    # the Watch app with the demo data on apple-watch, then the watch is stopped
```

The watch step creates the Apple Watch `apple-watch` (preset `watch-12-46`, a watchOS 27 runtime:
`x86sim runtime fetch 24S118`) and pairs it with the phone on its first run, then restarts both: x86sim launches
the companion Watch app only on a paired watch. The Watch app counts as running when it is still up
`SETTLE_SECONDS` (default 15) after the launch. A failed test or step makes the script exit non-zero; a failed
build skips the rest. `WATCH` overrides the watch's name.

`iphone-duo` and `apple-watch` are the machine's shared devices: other iOS projects use them too (through
`ios-sim`), side by side with Orbit's apps.

The three scripts build and run under `flock` on `~/.cache/ios-sim.lock` (`ORBIT_SIM_LOCK` or `IOS_SIM_LOCK`), the
lock `ios-sim` uses too, so simulator jobs of all projects run one at a time (a build beside a running simulator needs most of the memory); each waits up to 45 minutes for the
lock and names the job that holds it. Queue one simulator job at a time. `swift test`, `.github/orbit/linux-test.sh`
and `.github/orbit/checks.sh` need no simulator lock; check `free -m` before a Swift build beside a running simulator.
The scripts share the DerivedData of a checkout, `~/.cache/orbit-derived/<hash of its path>`, so worktrees do not
overwrite each other's builds. After removing a worktree, delete its DerivedData:
`rm -rf ~/.cache/orbit-derived/$(sha256sum <<< /path/to/worktree | cut -c1-12)` (the path as `pwd` prints it).

To keep a long run alive when the shell or agent that started it stops, use `systemd-run`; it needs the script's
absolute path. It waits for the script and exits with its status; the output goes to the journal. Leave out `-P`
(`--pipe`): with it, the script fails at its next output once the reader is gone.

```sh
unit=orbit-$(date +%s)
systemd-run --user --wait --collect --unit="$unit" -p WorkingDirectory="$PWD" "$PWD/scripts/local-extended.sh"
journalctl --user -u "$unit" -o cat | tail -n 40   # also while it runs
```

### Drive the app

After `scripts/local-simulator.sh` the app stays installed on `iphone-duo`. A cold start on a route is faster and
safer than tapping there:

```sh
phone() { timeout 120 x86sim --phone iphone-duo "$@"; }
app=dev.rudek.orbit
ready="$(phone get_app_container "$app" data)/tmp/orbit-ready"

rm -f "$ready"
phone launch --terminate-running-process "$app" -OrbitDemoData YES \
  -OrbitDemoMiniApps "/Volumes/SystemRoot$PWD/docs/examples" -OrbitRoute settings
timeout 90 bash -c 'until [[ -f "$1" ]]; do sleep 1; done' _ "$ready"

phone ui appearance dark                     # or light; the device is shared, so set it back
phone snapshot | head -n 40                  # labels and @refs of what is on screen
phone tap 'button:Default' && phone tap 'button:Home' && phone snapshot | head -n 40
phone openurl orbit://miniapp/steps          # a route in the running app
phone screenshot build/screen.png
```

- `-OrbitDemoData YES` shows fixed data and skips the data access prompt. With it, `-OrbitDemoMiniApps`
  replaces the installed mini-apps with those of a folder; alone it does nothing. The device sees the host's files
  under `/Volumes/SystemRoot`.
- Demo data puts invented machines and a network in the Library. `-OrbitDemoFleet stale` makes their report old, `-OrbitDemoFleet none` shows it
  without machines, and `-OrbitDemoFleet DIR` shows the report in `DIR/report.json` with the photos in `DIR/pictures/<id>`.
- The demo's machines have a terminal without a network, each in another state ([docs/terminal.md](docs/terminal.md)).
  `-OrbitDemoTerminal local` gives them real SSH connections instead, with a test key, to try one against a local sshd.
- `-OrbitRoute` takes the part of an `orbit://` link after the scheme: `overview`, `apps`, `settings`,
  `miniapp/<id>` and more (`OrbitRoute` in `Orbit/Navigation.swift`). `app/<id>`, a mini-app on its own, opens only
  with `openurl`; as `-OrbitRoute` it shows the overview.
- The app writes `tmp/orbit-ready` only with `-OrbitDemoData YES`, about a second after its first screen. Delete the
  file before each launch.
- Take a snapshot before you tap and use its labels. Join taps with `&&`: a tap that matches nothing exits 1, and
  the taps after it would hit the wrong screen.

## Docs

- [Mini-app format](docs/miniapp-format.md), its [JSON Schema](docs/miniapp.schema.json) and the
  [`window.orbit` types](docs/orbit.d.ts)
- [Data keys](docs/data-bindings.json): the one source for data keys; `node scripts/generate-bindings.mjs`
  writes the generated Swift, schema and doc sections from it
- [Executor](docs/executor.md): sign-in, sync, publishing and coding agents
- [Executor client contract](integrations/executor-orbit/IOS-CLIENT.md)
- [The `orbit` Executor app](integrations/executor-orbit/README.md) and its
  [`orbit-app` skill](integrations/executor-orbit/skills/orbit-app/SKILL.md)
- [Machines in the Library](docs/fleet.md): the report Orbit reads and how to supply it
- [Terminal](docs/terminal.md): SSH, keys and the Rex client
- [Logs](docs/logs.md)
- [App links](docs/app-links.md)

## License

[MIT](LICENSE). The app contains [SwiftNIO](https://github.com/apple/swift-nio), [SwiftNIO SSH](https://github.com/apple/swift-nio-ssh),
[Swift Crypto](https://github.com/apple/swift-crypto) and the Apple packages they use, all under the Apache License 2.0. Its terminal is
[libghostty-vt](https://ghostty.org), under the MIT License. The app shows all licences in Settings, "Acknowledgements".
