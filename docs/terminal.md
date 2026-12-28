# Terminal

`Orbit/Terminal` connects to the user's machines over SSH and to [Rex](https://www.superlogical.com/rex), a terminal multiplexer whose sessions
keep running on the machine. `Orbit/TerminalUI` has the screens. They open from the "Terminal" row of a machine's sheet.

## Screens

- `TerminalFlow` asks for the login first (`TerminalSetupScreen`), filled in from the [fleet report](fleet.md)'s `login`. The key gets
  onto the machine by copying its line, or by logging in once with a password that is not kept: `SSHIdentity.install` adds the line to
  `authorized_keys` if it is missing.
- `MachineTerminal` is the logic behind the screen: one `run()` per connection, the sessions, the open terminal, waiting and uncertain
  input. While uncertain input is shown, more typing joins it until the user sends or discards it; it waits with its terminal when the
  user opens another one. Text typed while a terminal opens goes to that terminal, in order. It never waits for `detach()`. Without Rex
  it opens a plain shell, and a new one after a drop.
- `Emulator` wraps libghostty-vt, the terminal emulator of [Ghostty](https://ghostty.org), without its renderer. `TerminalCanvas` draws
  its cells with Core Text, only when something changed and the screen is visible. A Rex terminal keeps the size Rex reports, so nothing
  is drawn in a size the program does not know yet. It keeps about 10,000 lines above the
  screen (4 MiB at 50 columns, 17 MiB at 200), in at most 24 MiB.
- A program's request to copy (OSC 52, up to 100,000 bytes) only shows a card with the text; the clipboard changes when the user taps
  Copy. An answered text is not asked about again while it keeps coming (`CopyOffers`). Several lines are pasted at once only into a program with bracketed paste, otherwise a card asks first. The cards show
  the whole text from left to right (`LegibleText`): characters known to be visible as they are, gaps and all others named.
  They say how many lines are below, and Copy or Paste waits until the end has been shown. A paste over 1 MB is refused.
- The key bar's Paste is the system's paste control, which needs no permission. x86sim draws it as a grey square and ignores taps on it.
- `scripts/fetch-ghostty-vt.sh` downloads the library's release into `Vendor/` before the project is generated; version and checksum are
  in `project.yml`. In the simulator's half it replaces the `XPAC` instructions, which x86sim cannot run; the device's half stays as released.
- In demo mode `DemoTerminalHost` plays the machines without a network, each with another state. In its shell, `help` lists the
  commands; `drop` cuts the connection.
- While the app is not active, a cover hides the terminal, also in the app switcher. Its content is never logged.

## SSH

- `SSHIdentityStore.device` keeps one Ed25519 key in this device's Keychain; it is not synced. `authorizedKeysLine()` is the line for
  `~/.ssh/authorized_keys`. A password works too and is never saved.
- `SSHLink` holds the one connection to a machine and opens it again after a drop. `connection()` gives shells (`shell`) and
  commands (`run`).
- A new host's key goes to the `confirm` closure, which shows its `fingerprint`. A changed key fails with `hostKeyChanged` and never
  asks; only `SSHHostKeyStore.forget` allows a new one. `close()` ends an attempt at once, also during the question, and cancels
  the task that asks.
- `TerminalMachineStore` saves address, port, user and the fleet machine's id, no secrets.
- Host keys must be Ed25519 or ECDSA; the library knows no RSA.

## Rex

```swift
let link = SSHLink(machine: machine, credential: .key(identity), hostKeys: SSHHostKeyStore()) { key in await ask(key.fingerprint) }
let rex = RexClient(dialer: link)
try await rex.connect()              // throws RexError.notInstalled or .notRunning without a server
let sessions = try await rex.sessions()   // again after each .sessionsChanged in rex.updates
let terminal = try await rex.attach(address, size: RexSize(columns: 80, rows: 24))
while let event = try await terminal.next() { … }
terminal.send("ls\n")
await terminal.detach()              // the session keeps running
```

- **Transport.** Each WebSocket runs over an SSH command channel through `rex __internal dial-stdio`, which Rex uses itself when a host
  refuses socket forwarding. Without it, `nc -U` or `python3` connects to the socket. Nothing is installed or started. OpenSSH allows
  ten channels per connection by default: one for the client and one per open terminal.
- **Reconnecting.** The client resumes with its token and each stream continues after the last byte read. When the server no longer
  has the stream (after 60 seconds), a `reset` event and a new snapshot follow. Call `wake()` when the app returns to the foreground.
  `attach` throws `offline` while the connection is down, as does every call after `connect()` failed: `connect()` again, then `attach`.
- **Input.** Text typed while offline waits and is sent in order. Rex cannot tell whether text it was sent just before a drop arrived, so
  such text is never sent again and comes out of `uncertainInput` for the screen to show. So does all text after it until
  `takeInputAgain()`, so the rest of a line never arrives without its start, and text that still waits when the terminal ends.
- **Size.** `attach` takes over the terminal's size and `detach` gives it back, on the next connection when it is offline. After a longer drop the client asks for the size only if
  nobody else has it.
- **Older servers.** The client speaks API revisions 0 to 69; titles or program states an older server lacks are nil.
