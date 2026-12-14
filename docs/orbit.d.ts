// window.orbit, bridgeVersion 1: what an Orbit web app (formatVersion 2) can call. See docs/miniapp-format.md#web-apps.
// Orbit data comes only through this API; the page may also use the network over https (fetch, CDN scripts).

/** A rejected call carries one of these codes. */
type OrbitErrorCode = "permission_denied" | "not_found" | "invalid_params" | "rate_limited" | "unavailable";

interface OrbitError extends Error {
  code: OrbitErrorCode;
}

/**
 * Dates are ISO 8601 / RFC 3339 strings with the device's offset ("2026-12-14T11:00:00+01:00"); pass them to `new Date()`.
 * `null` means Orbit has no value: no OS permission (Calendar or Reminders not allowed for Orbit), nothing read yet,
 * or a value that expired (yesterday's count after midnight). Counts are plain numbers.
 */
type OrbitDate = string;

/** `orbit.data.get({ source: "calendar" })`. Needs a `calendar.*` key (e.g. `calendar.today.count`) in the manifest's dataBindings. */
interface OrbitCalendar {
  source: "calendar";
  today: { count: number | null; remaining: number | null };
  tomorrow: { count: number | null };
  /** When the current event ends, or null when free now. */
  busyUntil: OrbitDate | null;
  /** When the next event starts, or null when busy or nothing is planned. */
  freeUntil: OrbitDate | null;
  /** The next up to 3 events, soonest first. */
  events: {
    title: string | null;
    start: OrbitDate | null;
    end: OrbitDate | null;
    location: string | null;
    /** The calendar's name. */
    calendar: string | null;
    /** The calendar's color, "#RRGGBB". */
    color: string | null;
  }[];
}

/** `orbit.data.get({ source: "reminders" })`. Needs a `reminders.*` key (e.g. `reminders.open.count`) in dataBindings. */
interface OrbitReminders {
  source: "reminders";
  counts: { open: number | null; today: number | null; overdue: number | null };
  /** The next up to 3 open reminders, by due date. */
  items: { title: string | null; due: OrbitDate | null; list: string | null }[];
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

interface Orbit {
  readonly bridgeVersion: 1;
  readonly app: { id: string; name: string; tint: string };
  /** The current theme. When it changes (dark mode), window gets an "orbit-theme" event with it as `detail`. */
  readonly theme: OrbitTheme;
  readonly data: {
    get(query: { source: "calendar" }): Promise<OrbitCalendar>;
    get(query: { source: "reminders" }): Promise<OrbitReminders>;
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
}
