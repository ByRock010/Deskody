import { expect, it } from "vitest";
import {
  firstRule,
  popularApplications,
  rulePlayed,
  withFirstRule,
} from "./firstRule";
import { defaultSettings, mergeQuickChanges, validateRule } from "./settings";
import type { Status } from "./types";

const app = (name: string) => ({ id: `id.${name}`, name, aliases: [] });
const track = {
  title: "Song",
  artist: "Artist",
  kind: "track" as const,
  url: "https://open.spotify.com/track/4LhgwcTWwJQc6DFTkLXVEc",
};

it("suggests installed work applications first and fills up with the rest", () => {
  const names = popularApplications(
    ["Aaa", "Figma", "Calculator", "Claude"].map(app),
    3,
  ).map((a) => a.name);
  expect(names).toEqual(["Claude", "Figma", "Aaa"]);
});

it("builds a valid rule and updates it instead of adding a second one", () => {
  const rules = defaultSettings().rules;
  const rule = firstRule(rules, undefined, app("Claude"), track);
  expect(validateRule(rule)).toBeNull();
  const saved = withFirstRule(rules, rule);
  expect(saved).toHaveLength(rules.length + 1);

  const again = firstRule(saved, undefined, app("Claude"), null);
  expect(again.id).toBe(rule.id);
  expect(again.action).toEqual({ kind: "play", playlist: null });
  expect(withFirstRule(saved, again)).toHaveLength(rules.length + 1);
  // Changing the application after going back also replaces the same rule.
  expect(firstRule(saved, rule.id, app("Figma"), track).id).toBe(rule.id);
});

it("switches off the bundled examples but not rules the person made", () => {
  const own = firstRule([], undefined, app("Notes"), null);
  const rules = [...defaultSettings().rules, own];
  const rule = firstRule(rules, undefined, app("Claude"), track);
  const enabled = withFirstRule(rules, rule).filter((r) => r.enabled);
  expect(enabled.map((r) => r.name)).toEqual(["Claude", "Notes"]);
});

it("counts the rule as played only after a new successful playback", () => {
  const rule = firstRule([], undefined, app("Claude"), track);
  const entry = (time: number, reason: string, action: string) => ({
    time,
    message: "",
    level: "info",
    playback: {
      app: "Claude",
      reason,
      ruleName: true,
      player: "Spotify",
      action,
    },
  });
  const status = (activity: ReturnType<typeof entry>[], error?: string) =>
    ({ activity, error: error ?? null, activeRule: rule.id }) as Status;
  expect(rulePlayed(status([]), rule, 100)).toBe(false);
  expect(rulePlayed(status([entry(99, "Claude", "Çal")]), rule, 100)).toBe(
    false,
  );
  expect(rulePlayed(status([entry(101, "Other", "Çal")]), rule, 100)).toBe(
    false,
  );
  expect(
    rulePlayed(status([entry(101, "Claude", "Duraklat")]), rule, 100),
  ).toBe(false);
  expect(
    rulePlayed(status([entry(101, "Claude", "Çal")], "x"), rule, 100),
  ).toBe(false);
  expect(rulePlayed(status([entry(100, "Claude", "Çal")]), rule, 100.9)).toBe(
    true,
  );
});

it("an old unsaved form cannot bring the introduction back", () => {
  const draft = defaultSettings();
  const next = { ...draft, onboardingDone: true };
  expect(mergeQuickChanges(draft, draft, next).onboardingDone).toBe(true);
});
