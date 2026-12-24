# Orbit · Your apps and widgets

Final design for one squashable iPhone PR. English UI. Build with the iOS 27.1 SDK, retain the iOS 27.0 deployment target.
The first useful thing on screen should belong to the owner. The old clock, prompt and wallpaper occupied nearly the entire display while a single app sat at the bottom.

## Seven decisions

1. **Board and Library**, with Add (+) and Settings (gear) in both root toolbars and search in Library, separate two lasting destinations from a short task and keep the catalog reachable from a long Board.
2. **Live widgets and a short launch row** give an app with a widget one useful presence by default, while explicit favorites always keep their one-tap launch target.
3. **Copy a brief, import a file, or send directly to a connected agent** covers tools with very different capabilities without requiring an Orbit AI account.
4. **A full-screen presentation with native Close, optional web Back and More** keeps app navigation distinct from returning to the exact place in Orbit where the app was opened.
5. **Remove conversational AI and automatic routing** because choosing a destination should tell the owner exactly who receives a request, while existing generator users and pending builds still need a working path.
6. **Ink controls, a quiet paper surface and real widget artwork** let owners recognize their apps by color while the system adapts navigation glass to each display.
7. **One inline activity row, details on demand** makes a waiting question or arriving app easy to find without interrupting an unrelated task.

Use Apple's [tab bar guidance](https://developer.apple.com/design/human-interface-guidelines/tab-bars) for navigation and [materials guidance](https://developer.apple.com/design/human-interface-guidelines/materials) for the separation between controls and content.

## Shell and composition

- Standard SwiftUI TabView, Board (`rectangle.3.group`) selected on ordinary cold launch, Library (`square.grid.2x2`). Each has its own NavigationStack, scroll position and selection. Both tabs always exist.
- Native large navigation titles. Leading Settings, trailing Add with high visibility priority. Board also has Edit Board (`slider.horizontal.3`) when there is content. Supply a label and SF Symbol to every toolbar item.
- Add and Settings each open a sheet with its own stack. Close returns to the originating tab. Use pushed pages within the active stack, Done on a sheet root and standard Back on children. Don't put Home buttons on sheets.
- One scene-local presentation coordinator. Keep the current tab, paths, query, filter, Add draft and presented item IDs separate from the shared OrbitModel. Resolve IDs against current data. Present a sheet from the visible host only.
- Sequence replacements via dismissal completion, including Open from a build or import. Preserve a dirty draft across opening Settings, sharing, switching tools or a standalone launch. Explicit Discard clears it. Keep one in-memory idea per target until sent, discarded or the scene ends. Never submit an idea on navigation.
- Retain the native pull-to-refresh gesture on both roots when connected. A result never switches tabs or opens a cover by itself. After a background sync adds items, use the idle Board activity slot for “{count} new in Library” until Library is viewed. Keep this hint session-only.

## Board

Order from top to bottom is title, exceptional activity, launch row if needed, live tiles, then a small “Edit Board” text button. No greeting, section boxes, date, clocks, explanatory header or connection badge on a healthy Board.

- **Favorites** is an ordered, horizontal, snapping strip of 72 pt wide buttons with 48 pt icons and two-line names, left aligned as a group. Show a partial next item when overflowing. No limit or pager. Tap opens immediately. Shortcuts retain kind badges.
- With no visible favorites in automatic mode use **Quick access** for up to four runnable items without a visible tile, in stable name/ID order. With favorites use only the favorites. Never invent favorite status. Omit an empty strip.
- Start the tiles directly below the strip. A caption at least 44 pt high below each face contains the app's small symbol, name and a trailing ellipsis menu. Name opens the app or, for widget-only items, Widgets. Keep the manifest artwork intact. Never stamp an extra title on it.
- Use the actual declared small, medium and large layouts, one family per app on Board. Keep extra large portrait and accessories in Widgets. Offer only explicitly authored families, even though WidgetKit can fall back to smaller layouts.
- A row holds two adjacent small tiles or one medium or large tile. A lone small stays square and leading. Never stretch it or silently substitute another layout. Preserve order and leave the unused half blank. A wide display places two such rows side by side, top aligned, in reading order.
- Use a LazyVStack of these groups with stable IDs. After safe insets and margins use one centered module up to 388 pt wide. At ≥668 pt available use two equal modules with a 16 pt gap, capped at 792 pt total. At accessibility sizes keep one module. At <312 pt available or accessibility sizes, stack tiles singly.
- For module width W and gap 12, small side is (W − 12)/2, medium W × that side, large W × W. In single-tile mode center small at up to 200 pt. Allow extra vertical space at large text sizes. Keep names and menus outside clipping.
- Render MiniAppWidgetContent with `actions.snapshot(model.snapshot, for: app, now: date)` and a shared every-minute TimelineView. Observe model changes immediately, including local state. No per-tile polling, WebViews, extension timelines or fake data.
- Medium and large keep the renderer's allowed component links and reminder toggles. Small uses its first visible allowed link when present. Faces without actions open the app or Widgets. Child actions win and never also launch the parent.
- For a small face or a face without component actions, put inert drawing inside a single button using the target above. For a medium or large face with component actions, leave the content interactive and make the caption the explicit launch button. In that case tapping blank space does nothing. Detect these actions from visible nodes in the current context. Never nest buttons or use a simultaneous whole-face gesture.
- Reuse MiniAppLink checks and ReminderToggle behavior, including undo and refresh. For Board taps, use a scoped optional handler in Shared/MiniApp/MiniAppRenderer.swift to call openURL or ReminderToggle.shared.tap, refresh system data and reload timelines on success, and show errors. Keep the existing intent path as the default in all targets. Supply this closure from Orbit only. Disable side effects in demo, previews and edit mode. Leave WidgetTap and the extension's refresh-on-background behavior alone.
- Caption menu and long press offer Size, App Info and Remove from Board. Favorites get App Info or Edit Shortcut and Remove from Favorites. Removal here is immediate and changes placement only.
- **Edit Board** opens a native List in edit mode with Favorites and Widgets sections. Reorder within each via move handles, remove with minus, change size via picker, add via “Choose favorites” and “Choose widgets” checklists. Show current selections and disable duplicate additions. Done applies, Cancel drops changes.
- “Use automatic layout” asks before replacing custom tile order and sizes. Keep favorites. When removing the last favorite in automatic mode, explain that Quick access will return. When no eligible widgets exist, explain “Your apps don’t include Board widgets yet.” and link to Add. No custom grid drag recognizer.

### What people see

| Library contents | First frame in automatic mode |
| --- | --- |
| 0 | A small monochrome layout symbol, “Your apps and widgets go here”, “Bring in a file or describe what you want to make.”, prominent “Add an app or widget” and plain “Connect Executor” for existing collections. Connected and empty shows “Sync now” instead. |
| 1 | A medium widget and caption if supplied, else the actual small or large. A plain runnable app or shortcut gets one Quick access button. An accessory-only item gets a “View widgets” row. |
| 3 | For example, an agenda across the width, then two small rings side by side. With only one widget, the other two apps sit above it in Quick access. Three plain apps occupy a single row. |
| 20 | At most three automatic tiles and four automatic launch targets. All explicit favorites remain reachable. Library has all 20. Custom layouts can include every eligible widget. |

- If only non-Board widgets remain, show “View widgets” with the item name for one, or “View widgets in Library” opening the Widgets filter for many. Never show a blank Board.
- If the owner removes everything from a custom Board, show “Your Board is empty”, “Edit Board” and “Open Library”. Never repopulate on sync.
- First launch uses these same states. No tour, compulsory connection, provider selection or batch permission sheet. Request data when needed through an explicit action, with “Review Data Access” available from Info, Widgets and build results. Preserve Health notices and separate records requests.

## Library and Info

- Use a native inset-grouped List with `.searchable` (“Search apps and widgets”) and a filter menu labeled with its selection. All, Apps, Widgets, Shortcuts. Apps includes web and declarative launchable apps. Widgets includes all items with any family. All lists each item once.
- Unfiltered, show “New” first, then “Recently opened” (last three), then “All other items” alphabetically. Exclude earlier rows from later groups. Omit empty headings and use a plain alphabetical list during search or filtering.
- Each row has a 40 pt icon, name, secondary summary or kind, optional “On this iPhone” for local imports, and a separate Info button. Tap a row to launch, a widget-only row to view Widgets, a shortcut to open its target. In the Widgets filter always open Widgets.
- Keep localized name/summary matching and Return to open a single result. Show “No matches for ‘…’”, Clear Search and “Describe a new app” with the query prefilled. Never turn a search into an automatic build. Empty Library offers Add and Connect or Sync.
- **App Info** shows icon, name, summary, origin and version. Group Open, Favorite toggle, Add to Board or Change Size, Widgets (family count) and Add to Home Screen. Hide unavailable actions, including launch, favorite and Home Screen icon for widget-only items.
- Next show app-specific settings, Data Access, Action Permissions, then Change App, Versions and Delete. Use existing settings, grant, version/rollback and HomeScreenSheet flows. Executor slug belongs here. Omit Change and Versions for local imports in this release.
- **Widgets** shows each declared family with a name, scaled-to-fit noninteractive preview, Board size control where eligible, and existing Home Screen and Lock Screen installation steps. “Add to Board” places content inside Orbit only. No button claims to install a WidgetKit widget.
- Shortcut Info opens the existing editor with target, catalog, URL or Shortcuts name, symbol, tint, artwork search, Save and Cancel. Provide Favorite and Delete Shortcut in a visible row menu too. Preserve fallback and failed-open feedback. Deleting a shortcut leaves its target installed.
- Confirm destructive changes by name. Synced copy reads “Delete ‘{name}’ from Executor and this iPhone? All versions will be lost and its widgets will be empty.” Require connection and wait for success. Local copy reads “Delete ‘{name}’ and its data from this iPhone?” Keep failures visible and retryable.

## Add

The large “Add” sheet lists **Describe an idea**, **Paste JSON**, **Choose a file** and **Add Shortcut** in that order. Below, show Builds when present and a single Executor row with actual state, last sync and Connect, Sign In Again or Sync Now. Settings owns credentials and agent selection.

### From an idea to this iPhone

1. Open Describe an idea. A growing text field asks “What should it show or do?” with an example “Show my next meeting and how long I have to get there.” Disable continuation for whitespace. No provider picker or conversation.
2. Show “Copy brief” as primary, Share, “View brief” and “Share format files” for the bundled schema and format guide. Explain “Paste this into Claude, ChatGPT, T3 Code, or another tool. Bring the JSON back here.” A copy confirms “Brief copied” inline and exposes Paste JSON and Choose a file without backing out.
3. Default output is **JSON file**, even when Orbit is connected. The external tool may have no Executor access. Choose the output above the copy button, independently of the direct send actions. Paste the brief in a new conversation, attach the format files if needed, then copy the returned JSON or save the file to Files. No vendor URL tricks or automatic clipboard reads.
4. **Without Executor**, review the returned manifest, choose “Add to this iPhone” and then Open or View Widgets. It works offline and participates in the same Library, Board, widget picker and Watch delivery. No later automatic upload.
5. **With Executor**, the same review also offers “Publish to Executor” with the organization shown. Publish as new, then wait for the installed UUID. Never create both a local and an Executor copy from one confirmation. The success page names the destination and offers Open or View Widgets plus Add to Board if eligible and absent.
6. **For an external tool already linked to Executor**, choose “Deploy through Executor” as brief output when Orbit is connected. Copy or share, paste in that tool, approve there, return to Orbit and tap Sync Now or pull to refresh. Look under New. Copied requests have no tracked progress or guaranteed callback.
7. **For direct builds**, when discovery is ready and canBuildWithAgent is true, offer “Send to T3 Code” or “Send to OpenCode”. Show the selected account and “This agent will build and publish to Executor.” Confirm Send, start a tracked build, then show its detail. This works with zero provider keys. While checking show “Checking coding agent…” and keep Copy available. If absent, link to Settings › Executor.
8. **Change App** opens this same flow targeted at the installed Executor app. Offer the deploy brief, direct agent and eligible secondary generator only. Include the slug and require fresh source. If disconnected, keep the draft and reconnect before sending. Never treat a returned new file as an edit.
9. **Build in Orbit** is a secondary disclosure only when connected and a provider is configured and available. Name the resolved provider and publishing destination before explicit submission. Respect Apple Intelligence format limits and hide this path for needsAgent edits. No silent switches on failure.

### Exact brief text

In both briefs substitute the owner's trimmed text verbatim for the final placeholder. Share format files exports the bundled documents for tools that cannot fetch the guide.

```text
Make one Orbit mini-app for my iPhone. Return just one complete JSON object, ready to save as my-app.miniapp.json.
Follow the attached Orbit format guide and miniapp.schema.json. If missing, use https://github.com/hrudek/orbit/tree/main/docs or ask me to attach both files.
Use formatVersion 1 with layout for an app, or 2 without layout or web for widgets alone. Include a small or medium widget where useful.
Use only documented components, actions and device data keys. Show missing data honestly. No web code, Executor queries, package wrapper, secrets or invented readings.
Include id, name, symbol, tint, version, dataBindings and widgets. Check the result against the schema. If the idea requires a web app or server, explain what needs Executor instead.
My request follows.
<idea>
```

For deployment, replace the entire JSON brief with this. On edits replace the second line with “Edit the existing Executor app `<slug>`. Read its current Git source first, preserve its identity and files, and commit against the current base.”

```text
Build and deploy an Orbit mini-app or widget for my iPhone using my connected Executor organization.
Create a new Executor app named Orbit · <Name> with an orbit- slug.
Read skills({app:"orbit",name:"orbit-app"}). Follow its package guide. Put the manifest without id in orbit.json, and any web page in ui/index.html.
Use only documented capabilities. Never read my personal data during development. Test with sample data on phone and Duo sizes and validate with tools.orbit.validate before deploying.
If you lack Executor access, stop and tell me. Otherwise deploy and report the slug, active version, tests and limitations.
My request follows.
<idea>
```

Direct builds reuse AgentBuildPrompt with the same intent and its mandatory package.build UUID, existing working-folder and deployment instructions. Replace the unconditional “web app” opening and the promise of automatic opening. Never include a tracking UUID in copied briefs, or append keys, logs, snapshots or source to either brief.

### Import contract

- Explicit PasteButton or paste field and a single-file JSON picker with scoped access. Read at most 1 MiB plus one byte off the main actor. Accept one UTF-8 object or a single fenced JSON block. Reject archives, package envelopes, trailing objects and arbitrary prose.
- Check raw required fields, types, supported version, ID and absence of web, package and Executor queries before normalization. Accept v1 declarative and v2 widget-only exactly as above. Decode with MiniAppManifest.decode and require zero MiniAppValidator issues. These are native checks, not full JSON Schema validation.
- Never run untrusted HTML, links, actions, queries or permission requests during review. Show the name, summary, kind, requested data sources, action categories, sizes and inert preview with an empty snapshot. Explain “Only add files from sources you trust.” Disable interaction including accessibility activation inside the preview.
- Report the first failing path and reason with Copy Error, Paste Again and Choose File. For web or server content say “This needs an Executor deployment” and offer the deploy instructions. Cancel changes nothing.
- Save once per confirmation, disable duplicate taps. For local install assign a fresh `local-<lowercase UUID>` after validation, check collisions and validate again. Never reuse an incoming ID, inherit grants, or replace an existing app. Warn on a matching name and require “Add another copy”.
- OrbitModel uses MiniAppStore.save/delete directly only for local IDs. Confirm the prefix plus UUID and absence of an OrbitAppStore install before local deletion. Never infer local ownership just because a deployment is unavailable. Reuse OrbitModel's catalog-change pipeline and deletion cleanup for settings, grants, state, widgets, Watch and shortcut parameters.
- Local manifests are outside OrbitApps deployment records. OrbitAppSyncer plans removals from those records alone. Preserve this boundary and the existing LegacyWipe completion flag. Never add mock deployment records or publish local files on connect.
- For publishing call the existing publish with nil base and baseVersion. Keep the source manifest out of the App Group until the deployment installs. If pending, show “Not saved yet” and open the existing Executor draft, including its retry, account and conflict rules. Do not retry by creating another app. Success uses the returned installed ID.

## Activity, connection and Settings

- One compact tappable status row below each root title, only with work or an issue. Priority is sign-in required, waiting for answer, failed or pending save, active, ready, sync issues, syncing. Show the most urgent title plus count of other items. Link to Builds or the relevant Executor detail. Keep other work reachable in Add.
- **Builds** lists queue items by attention then newest. Show name, destination, actual stage and indeterminate progress during work. Detail includes request, notice, real remote status, Cancel Build with confirmation, or Resume for paused work. Closing details leaves work running.
- **Waiting** reads “Answer in {agent}”. Use the returned task link if present. Otherwise show task title and instructions to open the agent. No made-up link or reply field. An idle thread is “Checking for app…” until matching package arrival or existing timeout.
- **Failure** keeps a readable cause, Retry with the named destination, Copy Brief, and Dismiss. For missing data show the existing explanation. Pending publications go to drafts. Never auto-present an error over another app. A late matching arrival supersedes failure.
- **Arrived** reads “{name} is ready” with Open or View Widgets, Review Data Access when relevant, and Dismiss. Clear on opening/dismissal. Keep existing background notifications and active-job restoration. Terminal queue history remains session-only. Independently installed IDs appear under New until opened.
- **Disconnected** is normal. Offer Connect in Add, Settings and the empty state. A sync in progress keeps content visible. First sync with zero items shows “Looking for your apps…” instead of an empty-state flash.
- **Offline** after a network failure reads “Offline · Showing saved apps” with Retry. Other failures show “Couldn’t sync” and detail. Preserve last working installs, report skipped packages, and never label a network failure as revoked credentials. Network-dependent mini-app features may be unavailable.
- **Expired** uses needsSignIn ahead of disconnected and shows “Sign in again to sync”. Preserve cached apps, active requests and drafts. Offer the existing OAuth flow, then sync. No repeated modal prompts.
- **Settings** uses native grouped lists. Order is Executor, Data Access, Health, Widgets, Watch, Logs, device and version, then AI providers. Preserve OAuth, token fallback, disconnect, account selection and agent tests. Rename “Complex apps go to” to “Coding agent”. Remove chat, layout detection and wallpaper copy.
- Retain Logs import, export, external handoff and explicit diagnostic summaries. Keep Keychain, provider sign-in, model choice, test and removal. Explain these apply to Build in Orbit. Remove chat-only fast-model controls. Use “ChatGPT subscription” in English.

## Running apps and adapting to Duo

- Ordinary openings use one fullScreenCover(item:) hosting a NavigationStack. Zoom only from the actual visible source keyed by surface, kind and ID. Use default presentation for links, missing sources and Reduce Motion. Close returns to the same tab, scroll, filter and query.
- Inline app title, leading “Close app” (xmark), “Back in {name}” (chevron.backward) only when WebAppHistory.canGoBack, trailing More (ellipsis) for App Info, Favorite, Widgets, app settings and Change App as available. Delete lives inside Info. No duplicate floating bar, tint wash, footer links, slug, Discard or AI button.
- Back calls WebAppHistory.goBack for anchors and pushState. It never dismisses. Close, the accessibility escape action and orbit.close() always dismiss, regardless of history. Keep external URL handling, bridge approvals, web failure Retry and Close, storage isolation and grants.
- Keep MiniAppLayout at readable width ≤560 pt, centered, with Health notices and ActionRunner prompts. Web content uses the full viewport. Resolve current manifests by ID. If removed, show “App not available” with Close. Reset a page for a different app or changed deployment, never for a fold.
- Standalone Home Screen and App Intent launches retain OrbitRoot's unmounted cold path and warm second UIWindow over sheets. Share the runner and web Back behavior, omit More and shell navigation. Close cold mounts Board, close warm uncovers the original UI and drafts. Retain orbitCovered and prompt cancellation.
- Only the frontmost host presents ExecutorApprovalAlert, including sheets, running apps and standalone windows. Preserve browser approval and resume exactly once. Keep action grant/confirmation replies separate from Executor approvals.

| Display | System navigation and content |
| --- | --- |
| Normal iPhone, portrait or landscape | Standard horizontal bars. Use measured safe width, scroll vertically, compact heights keep controls reachable. |
| Duo outer, both orientations | Vertical controls on the system edge. Prioritize Close, web Back and Add on their respective screens. Allow secondary items to overflow. |
| Duo inner portrait | Standard horizontal bars. Center one or two Board modules, lists at readable width and native adaptive sheets. |
| Duo inner landscape | Vertical bars, two modules when space permits. Reflow on fold, rotation and Split View, including a bar on the left. |

- Follow [Apple's Duo layout guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-iphone-duo) and [toolbar priorities](https://developer.apple.com/documentation/technologyoverviews/adjusting-bar-behavior-on-iphone-duo). Use `.visibilityPriority(.high)` where available, guard 27.1-only APIs. No model checks, inferred pose, remembered column or fixed right padding.
- In WebAppView measure the actual safe area outside the edge-to-edge container. Map leading/trailing to physical left/right using layout direction, propagate all four --orbit-safe-* values once via the existing theme update. Keep WKWebView identity, history, focus and JavaScript state on resize. Avoid double UIKit content adjustment.

## Visual system and accessibility

- Nominal light / dark sRGB values for custom content. Canvas #F3F4F6 / #101113, surface #FFFFFF / #1D1F22, primary ink and accent #191C20 / #F3F4F6, on-accent #FFFFFF / #17191C, secondary #60656D / #AEB4BD, hairline #DCDFE4 / #34383E. Use system semantic materials, backgrounds and separators in native lists, sheets and bars. Use system red for destructive actions and status symbols with text.
- SF Pro at default Dynamic Type. System large title 34 bold standard width, inline title 17 semibold standard, section headings 20 semibold slightly condensed (.condensed), rows 17 regular, actions 17 semibold, tile captions 15 medium, metadata 13 regular, favorite labels 12 medium. All other widths standard. Use relative text styles, tabular digits only for changing values.
- Spacing scale 4, 8, 12, 16, 20, 24, 32 pt. Content margins 16 compact, 24 wide, 24 between sections, 12 between faces and 4 before captions. Continuous 22 pt widget corners, no drop shadows. Use [16 pt widget margins](https://developer.apple.com/design/human-interface-guidelines/widgets), 12 on narrow small faces.
- Respect explicit manifest backgrounds and typography. Otherwise use a flat surface with 6% app tint and a one-physical-pixel separator. Native widget previews keep the shared background. No decorative gradients, glow, glass cards, sparkle symbols or colored status dots in Orbit chrome.
- App icons use solid tint and a centered SF Symbol at 44% of the side, semibold, white where it reaches 3:1 on the tile, dark otherwise; the same in light and dark mode. Continuous radius 25% of side. Preserve emoji, cached artwork, shortcut badges and owner-supplied symbols. Existing installed app icon stays.
- Prefer native transitions. Animate Board edits with a 0.22 s smooth transition, optional selection haptic on commit. Reduce Motion uses no geometry animation. Respect Reduce Transparency and Increase Contrast. No looping illustration, marquee, parallax or celebratory animation.
- Minimum 44 × 44 pt targets. Label icon controls with action and object. Give VoiceOver a heading, readable value/content, separate actionable elements and named alternatives to menus, dragging and swiping. Preserve source order across columns. Announce copy, failure, waiting and ready once, never every clock tick.
- At accessibility sizes change the favorites strip to a vertical list and stack status actions, let text wrap and grow, keep Info and Close reachable. Check Bold Text, Voice Control, keyboard dismissal, light/dark, long names and contrast on pale tints. Authored fixed-size art can require a larger family.

## Persistence and routing

- New Foundation-only BoardState in standard UserDefaults, JSON Data key `OrbitBoard.v1`. Store ordered favorites [PinRef], ordered tiles [{appID, family}], automatic flag, recent [PinRef] capped at three and unseen manifest IDs. Reuse tagged miniapp: and shortcut: references. Resolve live objects, never persist snapshots or names.
- Initialize after LegacyWipe.run, OrbitAppStore.reconcile and loading both stores. If no Board record, decode the existing `OrbitPins` bytes directly, tolerating malformed individual references and treating a missing key as no pins. Do not use load(migrating:) to synthesize four pins. Stable union dock then sidebar by typed ID. Skip known widget-only favorites, preserve unresolved pins for return, hide them while unavailable.
- Seed eligible tiles from favorited apps in order, then widget-only items, then other apps in stable localized name/ID order. Take three. Prefer medium, small, large for the first, then small, medium, large for the rest. Explicit pins may also have tiles. Prioritize pin order over an ideal arrangement.
- In automatic mode preserve valid existing tiles and fill vacancies on catalog changes, including the first sync after an empty launch. First manual widget change freezes the current list. Keep the editor draft separate from live recent/unseen state and reconcile against current IDs on Done. Removing a favorite never removes its tile. Use the same selection logic for reset. Do not mark the existing install base New.
- Diff old/new installed IDs at catalog mutation, independent of sync report ordering. Mark true additions New, never upgrades. Clear on open or preview, track successful launches only. On confirmed removal prune favorites, tiles, recent and unseen. On family loss choose the first supported preference or drop the tile. On conversion to widget-only drop its favorite.
- Save atomically as one defaults value after each mutation. Treat a valid empty record as deliberate. Preserve unreadable bytes under `OrbitBoard.recovery.v1` before rebuilding. No Board writes in demo mode. Use demo steps/sleep pins plus Steps medium, Sleep small and Water small if available. Preserve the supplied language of fixture and user content.
- After the existing one-time legacy cleanup leave `OrbitPins`, `OrbitWallpaper`, Wallpaper/photo.jpg, `OrbitSidebarCollapsed`, `orbit.systemBarSeen`, `OrbitDataAccessOffered`, provider keys and historical preferences intact for rollback. Do not rerun or expand LegacyWipe. Keep App Group, IDs, manifests, deployment records, build and draft formats intact.

| Existing URL under orbit:// | Behavior |
| --- | --- |
| overview, home | Board root |
| apps, drawer | Library root, clear stale search and filters |
| prompt, ask, ask?q=… | Add › Describe an idea, decode q once and merge with unsent text via OrbitRoute.draft. Never auto-send. |
| settings, executor, ai, permissions, health, watch, widgets | Settings root or the corresponding pushed page |
| logs, existing diagnostic file URLs | Logs, retain file import. JSON import is explicit inside Add only. |
| `miniapp/<id>` | Normal runner or Widgets for widget-only. Keep OrbitShared.miniAppURL and widget links. |
| `widgets/<id>` | Widgets directly, without mounting the app underneath |
| `app/<id>` | Strict existing OrbitLaunch standalone behavior, including invalid paths, unavailable items and OpenOrbitAppIntent |

Consume each pendingURL once, handle cold and warm routes, retain the launch grace period, -OrbitRoute overview, OrbitDemoData, OrbitDemoMiniApps and ScreenshotReadiness. Ignore malformed/foreign URLs. A navigation link must never discard an unrelated draft, send a request or publish a change.

## Implementation order and deletion boundaries

Each numbered change is a compiling checkpoint. Update callers, manifests and tests in the same checkpoint. Regenerate with XcodeGen after source-list changes. Keep SwiftUI/UIKit/WidgetKit hosts outside the Linux target.

1. **Extract dependencies first.** Add `"Orbit/Gateway"` to Package.swift logic and project.yml OrbitTests sources. Put BoardState.swift, LibraryIndex.swift, GatewayBrief.swift, ManifestImport.swift and ActivityStatus.swift there, Foundation only. Keep Navigation.swift, Design/AppPins.swift, AI, Executor, Shortcuts, WebRuntime, Shared and existing portable data files covered.
   Extract ChatData.permission as a nonisolated helper in SystemData/DataPermissions.swift. Switch BuildSupport.swift and forward existing ChatData callers to it. Move ExecutorBrowsing, withExecutorTimeout and its renamed timeout error from AI/ExecutorChatTools.swift to Executor/ExecutorBrowsing.swift, updating both the existing chat catch and ExecutorQueryFetcher.swift. Move FakeBrowser into OrbitTests/Fixtures.swift.
   Extract word normalization, similar and distance from AI/PromptRouter.swift into Shortcuts/ShortcutMatching.swift for ShortcutCatalog.swift. Keep old chat callers compiling until removal. Add BoardStateTests, LibraryIndexTests, GatewayBriefTests, ManifestImportTests and ActivityStatusTests.
2. **Add model capabilities alongside the old shell.** Extend OrbitModel.swift with Board storage, reconciliation, local install/delete, recents and arrivals. Exercise MiniAppStore + OrbitAppStore reconciliation, sync removal and LegacyWipe in OrbitAppSyncTests. Disable real writes and sends in demo. Keep old pin methods until shell swap. Read legacy pin bytes before any old seeding code can run.
   In Executor/ExecutorService.swift expose a typed sync failure kind captured in sync(), cleared on success or disconnect. Do not parse localized lastError.
   Add an explicit agent entry to AI/BuildQueue.swift with nil generator and agent decision set before pump. Fail explicitly on unavailable agent or launch failure before exposing Send. Preserve original/base, launchID, agent account, cancellation, polling, checkArrivals, cleanup and restore. Update Executor/AgentAppBuilds.swift brief. Add direct-path tests with no generator. Keep existing entry points compiling. Update fallback assertions in AgentBuildTests and BuildResilienceTests with that behavior change.
3. **Build the new screens while retaining the old entry point.** Add BoardScreen.swift, BoardEditor.swift, LibraryScreen.swift, AppInfoScreen.swift, AddScreen.swift, ImportScreen.swift and AppRunner.swift in Orbit. Reuse existing editors, grants, gallery and Build screens through callbacks. Extract gallery and shared layout from MiniAppScreen.swift with existing callers adjusted. Introduce tokens in Design/OrbitTheme.swift and OrbitTokens.swift without removing live members. Add the scoped renderer handler with a nil default and extend MiniAppRendererTests to cover action isolation.
4. **Switch shell and all hosts together.** Replace ContentView.swift and update Navigation.swift, OrbitRoot.swift, OrbitModel.swift, SettingsScreen.swift, SetupScreens.swift, PermissionsScreen.swift, ShortcutScreens.swift, ExecutorScreens.swift, BuildScreens.swift, AIScreens.swift, LogsScreens.swift and BuildSupport.swift including notification copy. Keep OrbitApp.swift window lifecycle. Update Actions/ActionViews.swift and ExecutorApprovalAlert presentation guards as needed. Preserve a minimal device/version row from LogsModel.deviceInfo. Move MiniAppRow, ScreenshotReadiness and Bundle.marketingVersion before deleting old definitions.
   Update WebApp/WebAppView.swift and WebRuntime/WebAppDocument.swift safe insets and WebRuntimeTests. Retain RenderProbe synthetic Duo fixtures. Simplify Design/OrbitList.swift to a native grouped list. Remove SystemColumnToolbar, SheetHomeItems, Design/Keyboard.swift column keys and lift modifiers, and custom surfaces only after replacing every use. Preserve keyboard dismissal.
   Delete AppsScreen.swift, ChatScreens.swift, obsolete MiniAppScreen shell, Design/{HomeViews,OrbitSidebar,OrbitWindow,PinMenu,Wallpaper,Appearance,DeviceInfo}.swift, Assets.xcassets/Wallpapers/ and scripts/wallpapers/. Wire HomeScreenSheet directly first. Remove old prompt/pills, pin UI, layout detector, PermissionsOnboarding and SetupState.swift. Update both source lists, delete AppearanceTests and adapt NavigationTests now.
5. **Remove unused chat and automatic dispatch as a unit.** Delete AI/{ChatSession,ChatEngine,ChatData,ChatProviders,PromptRouter,ExecutorChatTools}.swift and Shortcuts/{ShortcutCommands,AppIconCommands}.swift. Remove OrbitChatData, chat factory/readers, OrbitModel.fastModel, ExecutorService.chatTools(), chat-only ChatGPTProvider conformance and tool-call decoding, fast model helpers in APIKeyStore/AIProvider and unused free-text OnDeviceProvider/FoundationLanguageModel methods.
   Keep ChatGPTAuth, ChatGPT generation/SSE/refusal handling, provider listing, AIConversation, JSONValue, ConnectedTools, generator, composer, key storage, Logs and web/Executor clients. Trim Design/AppPins.swift to PinRef and legacy decoding/cleanup required by LegacyWipe. Remove obsolete AppPins extension in Shortcuts/AppShortcut.swift, chat letter-selection helpers in AppStoreIcon.swift and unused launcher helpers. Adapt legacy pin and launcher assertions in ShortcutTests and WidgetOnlyTests in the same step.
   Replace AI/BuildRouter.swift heuristics with route/status types. Update AI/MiniAppComposer.swift and BuildScreens.swift in lockstep. Composer explicitly enqueues Orbit, Send explicitly enqueues agent. Remove automatic fallback, switch-route UI and handoff branches in BuildQueue, MiniAppGenerator, ManifestExtractor and AnthropicProvider. Treat needsT3 as an actionable error. Preserve BuildRoute wire value “t3”, BuildRecord “t3Task” and active builds.json compatibility. A failed launch must never fall back to a generator, including after restore.
   Delete ChatTests and ExecutorChatTests after fixture extraction. Trim chat cases from ShortcutTests, ChatGPTTests and AIModelTests, keeping store, catalog matching, icon, login and generation tests. Replace AppPinsTests with migration coverage. Update AgentBuildTests, BuildResilienceTests, ConnectedToolsTests and WidgetOnlyTests for explicit selection. Keep queue, retries, timeout, arrival, late delivery, approval and cold/warm launch regressions.
6. **Document and verify.** Update README.md, docs/executor.md and obsolete navigation copy in docs/miniapp-format.md without changing contract headings or generated sections. Run .github/orbit/checks.sh, .github/orbit/linux-test.sh, scripts/local-simulator.sh, scripts/local-extended.sh and scripts/local-widget-renders.sh docs/examples. Keep all changes together for one squash merge to main and TestFlight.

## Review gates and scope

- Linux checks and Swift tests pass. Generated project compiles for app, widget, Watch and complications. Run the repository simulator smoke and extended tests during implementation, plus widget renders if shared rendering changed. Inspect screenshots, including real fixture content and the empty state.
- Demonstrate 0/1/3/20, only shortcuts, only accessories, missing permissions, dark mode and accessibility text. Verify mixed legacy pins with repeated and same-string IDs, empty custom Board, relaunch, later sync, family changes and actual deletion.
- Complete disconnected JSON → local install → relaunch → connect → sync without loss or upload. Reject invalid, oversized, web, Executor-query and package inputs with no side effects. Prove a published import uses the installed UUID and a pending publish resumes once.
- Demonstrate direct agent send without an AI key, wait, answer externally, cancel, retry, late arrival, restart and sign-in expiry. Verify copied briefs create no queue entries. Verify every deep link cold and warm, including standalone over a dirty sheet, approvals, web Back/Close and rotation during a form.
- Check every display row above on device or simulator, documenting any untested poses. Review especially Duo toolbar overflow, web safe edges, keyboard, widget child taps, stale previews and low-contrast owner tints. Confirm widget selection, Watch payload, shortcut artwork, app settings, grants, version rollback and diagnostic import.
- **Design gate.** Before the PR, screenshots of every root screen, sheet and state on the Duo's outer display, plus Board, Library and the runner on the inner display in both orientations, light and dark. The first frame has to look finished with the demo apps: aligned edges, one caption style, no truncated widget text, no empty chrome.
- **Out of scope** — no bundled starters, chat replacement, third-party client automation, local web execution from files, package/ZIP import, local-to-cloud conversion, local version management, Board cloud sync, canvas editor, custom fold controls, background push service, new manifest format or Watch/widget redesign.
- **Rollback risk** — revert the squash as one change. Existing pins remain available to the old UI. It can read local declarative manifests but lacks their management controls. Never purge these files on downgrade. Check upgrade and rollback with disposable data. Verify the merged main build live in TestFlight.

## Deviations from this plan

- **Colors.** System semantic colors replace the fixed hex values, so contrast settings and dark mode work without own code.
- **Margins and Board layout.** The margin is 20 pt, where the large title and the lists start. The Board starts at that edge instead of being centered; two modules fit from 616 pt.
- **Edit Board** is only in the toolbar. A second text button repeated it.
- **Runner.** The system overflow menu replaces an own More menu. Standalone apps use the same system bar with Close instead of floating buttons.
- **Settings** shows the AI providers as one row that opens the list.
- **Activity row.** Only a first sync appears there; routine syncs would make it flash on every launch.
- **Add** enqueues a build directly, so `MiniAppComposer` and `BuildObserver` are gone. The ten-minute agent pause after a failed launch is gone too, because no route falls back to another one.
- **Sending to the agent** needs a found account. While Orbit still looks for one, the action is not offered.
- **New shortcut.** Saving one from Add closes Add and shows the Library, where the shortcut is.
- **`ShortcutMatching`** is deleted with the chat, its only user.
- **Wording.** “Stop Build” replaces “Cancel Build”, because Cancel next to a dismiss button is ambiguous.
- **Touch targets inside widgets.** Links and reminder rows on the Board accept touches in up to 44 pt where there is room, without moving anything. Rows the owner's app places closer together keep that spacing, because a larger area would take taps from the neighbor. The same widget on the Home Screen has the same spacing.
- **App icons** look the same in light and dark mode. The tile uses the light variant of the tint; the symbol is white where white reaches 3:1 on it, and dark otherwise.
- **Builds without a saved agent.** A build saved by an earlier version does not name its agent. If it was not sent yet, Orbit asks which agent to use instead of picking one; if it is already running, Orbit keeps following it.
- **Sheets over App Info and running apps** go through `Navigator` like the editors, so one approval alert always appears in front.
- **Steps 3 and 4** landed in one commit; the old shell does not compile without its screens.

## HIG check

Checked with the final screenshots on the outer display and, for Board, Library and the runner, on the inner display in both orientations, light and dark.

- **Designing for iPhone Duo, Layout:** system bars move to the side or top by themselves; content keeps one leading edge and uses the inner width for two modules.
- **Tab bars:** two lasting destinations; Add and Settings are actions, so they are not tabs.
- **Toolbars:** system Close, Cancel and Done roles, one overflow menu, and Add keeps its place when space is short.
- **Modality, Sheets:** one sheet at a time; a sheet closes before the next opens; editors ask before unsaved changes are lost, by swipe and by button.
- **Action sheets, Alerts:** destructive choices name the action and use the destructive role; alerts appear only for failures.
- **Lists and tables, Search fields:** inset grouped lists; the search field stays visible above the Library.
- **Settings:** connection and access first, details of the device last; everything has a working default.
- **Buttons, Menus, Context menus:** one prominent action per screen; every context menu action is also in App Info or Edit Board.
- **Color, Dark Mode, Materials:** semantic colors, glass only from system bars, tint only from the owner's apps.
- **Typography, Accessibility:** text styles only; at accessibility sizes the launch row becomes a list and captions use the full width. Widget faces keep a fixed frame, so they limit the text size as Home Screen widgets do.
- **SF Symbols, Icons:** SF Symbols for actions; app icons come from the manifest.
- **Motion:** short fades and the system zoom; the Board does not animate with Reduce Motion.
- **Loading, Launching:** cached content appears first; build progress names the real step and shows no invented percentage. Deliberate: the app starts on the Board and does not restore the last tab, because the Board is the overview.
- **Onboarding, Privacy, Managing notifications:** no onboarding; each permission is asked for when it is needed, and notifications after the first build is queued.
- **Writing:** title-style capitals for titles and actions; errors say what to do next.
- **Widgets:** the page advises against copying widgets inside the app. Deliberate: the Board shows the owner's own widgets because opening them there is the purpose of the app, and they react to taps like the originals.
- **Drag and drop:** dropping a JSON file is left out; Paste, Choose File and opening a file from Files cover the import.

## Review gates that did not run here

- A real Executor account, sign-in expiry against the real server, agent delivery and signed push need the owner's account; tests cover these paths with a fake server.
- Partly folded poses, real Health data and the App Intents metadata need a device or a Mac.
- The upgrade and the revert on the owner's data are to be checked in TestFlight; tests cover reading old pins, builds and files.
