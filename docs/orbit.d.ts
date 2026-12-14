// window.orbit, bridgeVersion 1: what an Orbit web app (formatVersion 2) can call. See docs/miniapp-format.md#web-apps.
// Orbit data comes only through this API; the page may also use the network over https (fetch, CDN scripts).

/** A rejected call carries one of these codes. `cancelled`: the user said no to a delete. */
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
  /** Counts for today, whatever range was asked. */
  today: { count: number | null; remaining: number | null };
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
   * floating bar and the system keep covered. The baseline stylesheet pads <body> by them.
   */
  css: Record<string, string>;
}

/**
 * Subpages: call `history.pushState(state, "")` when opening one and render from `event.state` on the window's
 * "popstate" event. While the page has such history, Orbit's Back steps back inside the page (`history.back()`)
 * instead of closing the app. Changing `location` or `location.hash` is blocked.
 */
interface Orbit {
  readonly bridgeVersion: 1;
  readonly app: { id: string; name: string; tint: string };
  /** The current theme. When it changes (dark mode), window gets an "orbit-theme" event with it as `detail`. */
  readonly theme: OrbitTheme;
  readonly data: {
    get(query: { source: "calendar"; from?: OrbitDate; to?: OrbitDate; calendar?: string }): Promise<OrbitCalendar>;
    get(query: { source: "reminders"; includeCompleted?: boolean; list?: string }): Promise<OrbitReminders>;
    /**
     * Calls `listener` when reminders or calendars change (this page's writes, other apps, sync); returns an
     * unsubscribe function. Same as listening for the window's "orbit-data-changed" event.
     */
    subscribe(listener: () => void): () => void;
  };
  /** Writes run at once; delete first asks the user ("Soll diese Aktion wirklich ausgeführt werden?") and rejects with `cancelled` on no. */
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
