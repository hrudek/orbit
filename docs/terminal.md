# Terminal

`Orbit/Terminal` connects to the user's machines over SSH and to [Rex](https://www.superlogical.com/rex), a terminal multiplexer whose sessions
keep running on the machine. It has no screens yet.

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
- **Input.** Text typed while offline waits and is sent in order. Rex cannot tell whether text it was sent just before a drop arrived, so
  such text is never sent again and comes out of `uncertainInput` for the screen to show. So does text that still waits when the
  terminal ends.
- **Size.** `attach` takes over the terminal's size and `detach` gives it back, on the next connection when it is offline. After a longer drop the client asks for the size only if
  nobody else has it.
- **Older servers.** The client speaks API revisions 0 to 69; titles or program states an older server lacks are nil.
