// window.orbit, bridgeVersion 1: what an Orbit web app (formatVersion 2) can call. See docs/miniapp-format.md#web-apps.
// Orbit data comes only through this API; the page may also use the network over https (fetch, CDN scripts).
// Data, in this order: orbit.data (the iPhone's reminders, calendars and Health), orbit.executor (connected services),
// localStorage/IndexedDB only for the app's own entries, a public https API only for what neither covers.
// Never invented or hard-coded "real" data. Dates and numbers in the device locale: Intl/toLocale* with undefined.

/** What `orbit.haptic` plays: an impact, a selection tick or a notification, as in the `system.haptic` action. */
type OrbitHaptic = "light" | "medium" | "heavy" | "selection" | "success" | "warning" | "error";

/**
 * A rejected call carries one of these codes. `cancelled`: the user said no to a delete or an Executor approval.
 * `unavailable`: also Orbit not connected to Executor or an Executor tool that failed (the message says which).
 */
type OrbitErrorCode = "permission_denied" | "not_found" | "invalid_params" | "rate_limited" | "unavailable" | "cancelled";

interface OrbitError extends Error {
  code: OrbitErrorCode;
}

/**
 * Dates Orbit returns are RFC 3339 strings with the device's offset ("2026-12-14T11:00:00+01:00"); pass them to
 * `new Date()`. Dates a page sends may be RFC 3339 (`toISOString()` works) or "YYYY-MM-DD" for a whole day.
 */
type OrbitDate = string;

/** Granted, or denied: then counts are null and the lists empty. Orbit asks for access on the first call. */
type OrbitAccess = "granted" | "denied";

/** A reminder list or a calendar. */
interface OrbitList {
  title: string;
  /** "#RRGGBB". */
  color: string | null;
  /** Where new reminders or events go when no list or calendar is named. */
  default: boolean;
}

interface OrbitEvent {
  /** One id per occurrence of a repeating event. */
  id: string;
  title: string;
  start: OrbitDate;
  end: OrbitDate;
  allDay: boolean;
  location: string | null;
  notes: string | null;
  /** The calendar's name. */
  calendar: string;
  /** The calendar's color, "#RRGGBB". */
  color: string | null;
  /** Part of a repeating series; update and delete change this occurrence only. */
  recurring: boolean;
}

/** `orbit.data.get({ source: "calendar", from?, to?, calendar? })`. */
interface OrbitCalendar {
  source: "calendar";
  access: OrbitAccess;
  /**
   * Events today and still to come today, in the asked calendar (all calendars when none is named), whatever
   * range was asked.
   */
  today: { count: number | null; remaining: number | null };
  /** Events tomorrow, in the same calendars. */
  tomorrow: { count: number | null };
  /** When the current event ends, or null when free now. */
  busyUntil: OrbitDate | null;
  /** When the next event starts, or null when busy or nothing is planned. */
  freeUntil: OrbitDate | null;
  /** Every event overlapping the range (default: today and the next 6 days), by start; at most 500. */
  events: OrbitEvent[];
  calendars: OrbitList[];
}

interface OrbitReminder {
  id: string;
  title: string;
  notes: string | null;
  /** For a reminder without a time: the start of its day (dueHasTime false). */
  due: OrbitDate | null;
  dueHasTime: boolean | null;
  /** 0 none, 1 high, 5 medium, 9 low. */
  priority: number;
  list: string;
  color: string | null;
  completed: boolean;
  completedAt: OrbitDate | null;
}

/** `orbit.data.get({ source: "reminders", includeCompleted?, list? })`. */
interface OrbitReminders {
  source: "reminders";
  access: OrbitAccess;
  /** About the open reminders returned. */
  counts: { open: number | null; today: number | null; overdue: number | null };
  /** Every open reminder (with includeCompleted also the completed ones, after them), soonest due first; at most 500. */
  items: OrbitReminder[];
  lists: OrbitList[];
}

/**
 * An Orbit data key that Health or the step counter fills (docs/data-bindings.json): "health.steps.today",
 * "health.sleep.asleep", "health.activity.move", "health.workout.last.type", or "health.<type>.<aggregation>" such
 * as "health.heartRate.latest", "health.bodyMass.latest", "health.activeEnergyBurned.today".
 */
type OrbitHealthKey = `health.${string}`;

/** One key's current value. */
interface OrbitHealthValue {
  /** In the key's base unit (count, kcal, m, kg, mL, bpm; a fraction 0–1 for percentages; seconds for durations); text and dates (RFC 3339) as strings. */
  value: number | string;
  /** Formatted for display in the device locale: "6.843", "4,2 km", "7 Std., 32 Min.". */
  text: string;
  updatedAt: OrbitDate | null;
}

/**
 * `orbit.data.get({ source: "health", keys })`: 1 to 24 keys, read from HealthKit on the device (works offline).
 * An unknown key rejects with `invalid_params`.
 */
interface OrbitHealth {
  source: "health";
  /**
   * "notRequested": call `orbit.health.requestAccess()` (from a button). "requested": Orbit asked; HealthKit never
   * says what was shared. "unavailable": no Health on this device.
   */
  access: "requested" | "notRequested" | "unavailable";
  /** Every requested key; null when there is no data or it was not shared. */
  values: Record<OrbitHealthKey, OrbitHealthValue | null>;
}

/** New reminder or patch. In a patch, a missing field stays; null clears notes or due. */
interface OrbitReminderFields {
  title?: string;
  notes?: string | null;
  /** RFC 3339 for a time (adds an alert), "YYYY-MM-DD" for a day. */
  due?: OrbitDate | null;
  /** A list's title; default list when missing. */
  list?: string;
  priority?: number;
  completed?: boolean;
}

interface OrbitEventFields {
  title?: string;
  /** Required for create. "YYYY-MM-DD" makes an all-day event. */
  start?: OrbitDate;
  /** Default: one hour after start (a day for all-day events); a moved start keeps the duration. */
  end?: OrbitDate;
  allDay?: boolean;
  location?: string | null;
  notes?: string | null;
  /** A calendar's title; the default calendar when missing. */
  calendar?: string;
}

interface OrbitTheme {
  dark: boolean;
  /** The app's tint as a CSS color. */
  tint: string;
  /** CSS colors; also set as --orbit-bg, --orbit-surface, --orbit-text, --orbit-secondary, --orbit-tint. */
  colors: { background: string; surface: string; text: string; secondary: string; tint: string };
  /** Corner radius in px (--orbit-radius). */
  radius: number;
  /** Body text size in px, following Dynamic Type (--orbit-font-size). */
  fontSize: number;
  /**
   * Every CSS variable Orbit sets on <html>, including --orbit-safe-top/right/bottom/left: the space Orbit's
   * floating bar and the system keep covered (on the iPhone Duo's unfolded display --orbit-safe-right includes its
   * system column). The baseline stylesheet pads <body> by them. Orbit also keeps --orbit-content-width (the width
   * between the left and right insets, in px) on <html>, and the class `orbit-wide` when that is 600 px or more
   * (unfolded Duo, landscape); both update on rotate and fold.
   */
  css: Record<string, string>;
}

/**
 * Subpages: call `history.pushState(state, "")` when opening one and render from `event.state` on the window's
 * "popstate" event. While the page has such history, Orbit's Back steps back inside the page (`history.back()`)
 * instead of closing the app. Links to an anchor on the page (`href="#section"`, `location.hash`) jump there and
 * count as history too; any other change of `location` is blocked, and links to other pages open outside Orbit.
 */
interface Orbit {
  readonly bridgeVersion: 1;
  readonly app: { id: string; name: string; tint: string };
  /** The current theme. When it changes (dark mode), window gets an "orbit-theme" event with it as `detail`. */
  readonly theme: OrbitTheme;
  readonly data: {
    get(query: { source: "calendar"; from?: OrbitDate; to?: OrbitDate; calendar?: string }): Promise<OrbitCalendar>;
    get(query: { source: "reminders"; includeCompleted?: boolean; list?: string }): Promise<OrbitReminders>;
    get(query: { source: "health"; keys: OrbitHealthKey[] }): Promise<OrbitHealth>;
    /**
     * Calls `listener` when reminders, calendars or Health values change (this page's writes, other apps, sync); returns an
     * unsubscribe function. Same as listening for the window's "orbit-data-changed" event.
     */
    subscribe(listener: () => void): () => void;
  };
  /** Writes run at once; delete first asks the user ("Do you really want to do this?") and rejects with `cancelled` on no. */
  readonly reminders: {
    create(fields: OrbitReminderFields & { title: string }): Promise<OrbitReminder>;
    update(id: string, patch: OrbitReminderFields): Promise<OrbitReminder>;
    /** `update(id, { completed: done })`. */
    complete(id: string, done?: boolean): Promise<OrbitReminder>;
    delete(id: string): Promise<{ deleted: true; id: string }>;
  };
  readonly calendar: {
    create(fields: OrbitEventFields & { title: string; start: OrbitDate }): Promise<OrbitEvent>;
    update(id: string, patch: OrbitEventFields): Promise<OrbitEvent>;
    delete(id: string): Promise<{ deleted: true; id: string }>;
  };
  /** Read-only: logging to Health stays a native action of layout apps. */
  readonly health: {
    /** Orbit's Health request: iOS shows its sheet once per new type. Resolves to the access afterwards. */
    requestAccess(): Promise<{ access: OrbitHealth["access"] }>;
  };
  /**
   * Executor's app tools (Gmail, GitHub, notes …) through Orbit's Executor connection. Paths look like
   * "tools.gmail.listMessages" or 'tools["t3-code"].t3_thread_read'. Find them with `search` and read their
   * inputs with `describe`; never guess a path or an input name.
   */
  readonly executor: {
    /**
     * Runs one tool and resolves to its plain value. When Executor pauses the call for approval, Orbit asks
     * the user; a decline rejects with `cancelled`. Not connected or the tool failed: `unavailable`.
     */
    call(request: { path: string; input?: Record<string, unknown> }): Promise<unknown>;
    /** Executor's `search`: `{ items: [{ path, description, … }], … }`, tool paths with their input types. `limit` 1–50. */
    search(query?: { query?: string; namespace?: string; limit?: number; offset?: number }): Promise<unknown>;
    /** Executor's `describe`: the full signatures of 1–20 tools. */
    describe(request: { paths: string[] }): Promise<unknown>;
  };
  /** Plays haptic feedback (default "success"); throws a TypeError for an unknown style. */
  haptic(style?: OrbitHaptic): void;
  /** Closes the app. */
  close(): void;
}

declare const orbit: Orbit;
interface Window {
  readonly orbit: Orbit;
}
interface WindowEventMap {
  "orbit-theme": CustomEvent<OrbitTheme>;
  "orbit-data-changed": Event;
}

/**
 * The component kit: CSS classes Orbit loads into every page (Orbit/WebRuntime/WebAppDocument.swift `kitCSS`), in
 * Orbit's look, light and dark. All rules have zero specificity, so the page's own CSS wins. Use them instead of
 * inventing styles.
 *
 * Layout, by the width actually available (not the device):
 * - `orbit-page`: a readable column (42rem), centered on wide screens; `orbit-page wide` for dashboards and
 *   list/detail (72rem). It is a size container for `orbit-split`.
 * - `orbit-split`: list and detail side by side once its `orbit-page` is 40rem wide, stacked below that.
 * - `orbit-columns`: as many columns of at least 17rem as fit. `orbit-grid`: tiles of at least 9.5rem.
 * - `orbit-stack`: column, 16 px gap.
 *
 * Plain semantic HTML plus these classes covers most apps; add page CSS only for what they lack. One column on the
 * phone; on the unfolded Duo use the width (`orbit-page wide` with `orbit-split`, `orbit-grid` or `orbit-columns`)
 * and keep body's `--orbit-safe-*` padding. Orbit's design check (MiniAppDesign, Executor's `designIssues`)
 * reports text below 11 px as an error, which in-app generation sends into a repair round, and less native
 * patterns as warnings.
 *
 * Content:
 * - `orbit-title`: large title. `orbit-section-header`: small uppercase label above a group.
 *   `orbit-section-footer`: small note below a group.
 * - `orbit-list`: a grouped list (surface, rounded). Its children are `orbit-row` (div, button, a or label; 44 px high,
 *   iOS separators, pressed state on button, a and label). Inside a row: `orbit-row-body` holding `orbit-row-title`
 *   and `orbit-row-detail`, then `orbit-row-accessory` at the end. `orbit-chevron` (alone or on the accessory) adds
 *   the disclosure chevron of a row that opens something.
 * - `orbit-card`: a surface with radius and padding.
 * - `orbit-stat` (div, button or a) in an `orbit-grid`: a tile with `orbit-stat-label` and `orbit-stat-value`.
 * - `orbit-badge` (tint), `orbit-badge secondary`, `orbit-badge destructive`: a count or short label in a capsule.
 * - `orbit-empty`: a centered hint with an optional `<strong>` title. `orbit-loading`: pulsing placeholder text.
 *
 * Controls (44 px touch targets, pressed and focus-visible states):
 * - `orbit-button` (primary, tint), `orbit-button secondary`, `orbit-button destructive`.
 * - `orbit-input`: input, select or textarea (at least 16 px text, so iOS does not zoom on focus).
 *   `orbit-search`: on `<input type="search">`, a capsule search field with a magnifier.
 * - `orbit-checkbox`: on `<input type="checkbox">`, a round iOS checkmark; put it in a `label.orbit-row`.
 * - `orbit-switch`: on `<input type="checkbox">`, an iOS switch; put it at the end of a `label.orbit-row`.
 * - `orbit-segmented`: a segmented control. Its children are buttons (selected with `aria-pressed="true"`,
 *   `aria-selected="true"` or class `selected`) or labels holding a radio input (selected when checked).
 * - `orbit-sheet`: on `<dialog>`, opened with `showModal()`, a bottom sheet clear of the safe area.
 * - `orbit-safe`, `orbit-safe-top`, `orbit-safe-bottom`: padding by the safe area, for fixed or full-bleed parts.
 *
 * Unless `web.baseStyle` is false, plain elements look native too: headings, top-level `ul`/`ol` as grouped lists,
 * buttons, text, date, select and range fields, textarea, progress, `details` with a chevron, `dialog`, a tinted
 * `accent-color` and a focus ring.
 *
 * Also always on: `box-sizing: border-box` on the kit's classes (on every element unless `web.baseStyle` is false), the system font, fallbacks for the `--orbit-*` variables plus
 * `--orbit-separator`, `--orbit-fill` and `--orbit-destructive`, and no motion when the system asks to reduce it. And Orbit's native rules, which a page cannot turn off: the viewport
 * `width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover` (a page's own
 * viewport is overwritten), no pinch or double-tap zoom, no text size adjust, tap highlight, long-press callout or
 * link preview, images and links not draggable (unless `draggable="true"`), and text selection only in inputs,
 * textareas and contenteditable.
 */
type OrbitKitClass =
  | "orbit-title" | "orbit-section-header" | "orbit-stack" | "orbit-list" | "orbit-row" | "orbit-row-body"
  | "orbit-row-title" | "orbit-row-detail" | "orbit-row-accessory" | "orbit-card" | "orbit-button" | "secondary"
  | "destructive" | "orbit-input" | "orbit-checkbox" | "orbit-empty" | "orbit-loading" | "orbit-safe"
  | "orbit-safe-top" | "orbit-safe-bottom" | "orbit-page" | "wide" | "orbit-split" | "orbit-columns" | "orbit-grid"
  | "orbit-stat" | "orbit-stat-label" | "orbit-stat-value" | "orbit-badge" | "orbit-section-footer" | "orbit-chevron"
  | "orbit-search" | "orbit-switch" | "orbit-segmented" | "selected" | "orbit-sheet";
