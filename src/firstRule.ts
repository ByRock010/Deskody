import type { InstalledApplication, Rule, Status, TrackResult } from "./types";

const popular = [
  "claude",
  "visual studio code",
  "cursor",
  "chatgpt",
  "xcode",
  "figma",
  "notion",
  "obsidian",
  "microsoft word",
  "word",
  "pages",
  "slack",
  "terminal",
  "windows terminal",
  "iterm",
  "google chrome",
  "safari",
  "firefox",
  "notes",
];

export const sameApplication = (
  a: InstalledApplication,
  b: InstalledApplication,
) => a.name.toLowerCase() === b.name.toLowerCase();

/** Installed work applications first, so most people choose without searching. */
export function popularApplications(
  apps: InstalledApplication[],
  limit = 8,
): InstalledApplication[] {
  const found = popular
    .map((name) => apps.find((app) => app.name.toLowerCase() === name))
    .filter((app) => app !== undefined);
  return [...found, ...apps.filter((app) => !found.includes(app))].slice(
    0,
    limit,
  );
}

/** Build the first rule, reusing the one made earlier for the same application. */
export function firstRule(
  rules: Rule[],
  previousId: string | undefined,
  app: InstalledApplication,
  track: TrackResult | null,
): Rule {
  const existing = rules.find(
    (r) =>
      r.id === previousId ||
      (r.matcher.kind === "apps" &&
        r.matcher.value.length === 1 &&
        r.matcher.value[0].id === app.id),
  );
  return {
    id: existing?.id ?? crypto.randomUUID(),
    name: app.name,
    enabled: true,
    priority: 50,
    matcher: { kind: "apps", value: [app] },
    action: track
      ? {
          kind: "play",
          playlist: track.url,
          trackLabel: [track.title, track.artist].filter(Boolean).join(" · "),
        }
      : { kind: "play", playlist: null },
  };
}

/**
 * Add the first rule. The bundled examples stay in the list but are switched off:
 * nobody chose them, and one for the same application would compete with this rule.
 */
export function withFirstRule(rules: Rule[], rule: Rule): Rule[] {
  const others = rules
    .filter((r) => r.id !== rule.id)
    .map((r) =>
      r.matcher.kind !== "apps" &&
      r.action.kind === "play" &&
      !r.action.playlist
        ? { ...r, enabled: false }
        : r,
    );
  return [rule, ...others];
}

/** The worker logs an action only after the player accepted it; matching alone is not playing. */
export function rulePlayed(
  status: Status,
  rule: Rule,
  savedAt: number,
): boolean {
  return (
    !status.error &&
    status.activity.some(
      (entry) =>
        entry.time >= Math.floor(savedAt) &&
        entry.playback?.ruleName === true &&
        entry.playback.reason === rule.name &&
        entry.playback.action === "Çal",
    )
  );
}
