# Logs

The Logs screen (sidebar › Diagnostics › Logs, or `orbit://logs`) shows what Orbit can legitimately see about itself, lets you filter and export it, and hands it to an AI. This page documents what iOS allows and what it does not.

## What an iOS app cannot do

- **Read the whole device's log.** `OSLogStore(scope: .system)` is unavailable on iOS; only `.currentProcessIdentifier` works. There is no public API or entitlement that gives an App Store or TestFlight app other processes' unified log entries. Private entitlements are out of scope.
- **Read its extensions' unified log.** Widgets and the keyboard are separate processes, so the app's `OSLogStore` never contains their entries. The Watch app runs on another device and is not covered.
- **Stream device logs live.** That needs a computer: on Linux, libimobiledevice's `idevicesyslog` over USB (or `pymobiledevice3 syslog live`); on a Mac, Console.app or `log stream` against a paired device. This is out of scope for the app.

## Sources the app does read

| Source | What | Limits |
| --- | --- | --- |
| Orbit app, Widgets, Keyboard | `OrbitLog` (Shared/OrbitLog.swift) writes JSON Lines to `Logs/orbit-log.jsonl` in the App Group and mirrors each entry to `os.Logger` (subsystem `dev.rudek.orbit`). | The file is capped at 512 KB; past that, the oldest lines are dropped down to 384 KB. Writers in one process share a lock, and writers in different processes use `flock` on a lock file. The keyboard runs without Full Access, so iOS can deny it the App Group container and its entries may be missing. |
| System log (this launch) | `OSLogStore(scope: .currentProcessIdentifier)`: Orbit's own process, including messages from Apple frameworks inside it. | Only the current launch. At most the newest 2,000 entries. Entries already in the shared buffer are not shown twice. |
| MetricKit | `MXDiagnosticPayload`s for Orbit: crashes, hangs, CPU and disk-write exceptions, slow launches. Stored as JSON in `Logs/MetricKit/`. | Since iOS 15, diagnostics arrive at the next launch after the event. iOS collects them only while Share With App Developers is on (Analytics & Improvements). The simulator gets none. |
| Imported files | Files the user exports from iOS and opens in Orbit. See below. | Copied into Application Support/ImportedLogs. Delete them by swiping. |

## Importing device-wide material

Diagnostic data for the whole device is available only through exports that the user starts:

- **`.ips` reports.** In Settings › Privacy & Security › Analytics & Improvements › Analytics Data, pick a report, tap Share, then choose Orbit (or Save to Files and import it with Logs › More › Import files…). Orbit reads the JSON header and the body and shows the app, versions, OS, device model, exception, termination reason and the crashed thread's frames (up to 20). Other report types (jetsam, stackshot, analytics) show their header fields and the first 4,000 characters of the body.
- **sysdiagnose.** Trigger it with both volume buttons and the side button held briefly. After about 10 minutes it appears in Analytics Data as `sysdiagnose_….tar.gz`. Share it to Orbit or import it from Files; an unpacked folder works too. Orbit streams the archive and lists its files (first 5,000). It keeps the start of up to 60 text files (`.log`, `.txt`, `.ips`, `.crash`, `.json`, `.csv`, …), at most 256 KB each and 4 MB in total. The unified log inside (`system_logs.logarchive`) is a binary format; read it with Console.app or `log show` on a Mac.
- **Text logs** (`.log`, `.txt`, `.crash`): the first 256 KB.

Orbit declares `.ips`, `.crash`, `public.log`, gzip and tar documents (`CFBundleDocumentTypes`, rank Alternate), so it appears as a target in the share sheet. The file importer accepts any file or folder.

## Filter, export, share

- Filters: minimum level, sources, time range (hour, day, week, all) and text search. Text search covers message, category, subsystem, details and file name. Select entries with More › Select entries to act on just those.
- Export as plain text or JSON. The header has the device model identifier, iOS version, Orbit version and build, export time and active filter, and nothing personal beyond what is in the entries. Files are capped at 2 MB. Over the cap, the oldest entries are dropped and the header says how many. A single entry's details are cut at 20,000 characters.

## Send to AI

All hand-offs start with: "Here are logs from my iPhone app Orbit. Find errors and likely causes:".

- **T3 Code**: launches a thread in the Orbit project through Executor (`t3_thread_launch`, the same integration as "An T3 Code senden"). The logs are capped at 60 KB, and the header notes any truncation. Needs Executor to be connected.
- **Claude / ChatGPT**: opens `https://claude.ai/new?q=…` or `https://chatgpt.com/?q=…` (see `docs/app-links.json`). This is used only while the encoded URL stays at or under 6,000 characters. Longer URLs risk an HTTP 414 before the app opens. Past that limit, Orbit copies the full prompt to the clipboard, says so, and opens `https://claude.ai/new` or `https://chatgpt.com/#native` for you to paste.
- **Other apps (OpenCode, Codex, …)**: copies the text to the clipboard and opens the share sheet with the exported `.txt` file.
- **Summarize in Orbit**: sends up to 100 KB to the configured provider (Anthropic or DeepSeek, with the key from Setup › AI providers) and shows a short list of errors and likely causes. On devices with Apple Intelligence, an on-device option uses the Foundation Models framework, with the newest 12 KB of logs.
