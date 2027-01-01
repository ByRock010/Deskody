import { describe, expect, it } from "vitest";
import {
  angleOf,
  byOrder,
  FIXED,
  follow,
  ringValue,
  stations,
} from "./dialMath";
import { setLanguage } from "./i18n";
import { ruleApp, ruleMusic, ruleSentence, ruleSubject } from "./ruleText";
import type { Action, Matcher, Rule } from "./types";

const rule = (matcher: Matcher, action: Action, extra: Partial<Rule> = {}) => ({
  id: "a",
  name: "Rule",
  enabled: true,
  priority: 50,
  matcher,
  action,
  ...extra,
});
const app = (name: string) => ({ id: `com.${name}`, name, aliases: [] });

describe("stations", () => {
  it("stand evenly around the top and never overlap", () => {
    expect(stations(0, 0)).toEqual([]);
    expect(stations(1, 0)).toEqual([{ index: 0, angle: 0, away: 0 }]);
    for (let count = 2; count <= FIXED; count++) {
      const angles = stations(count, 0).map((s) => s.angle);
      expect(angles).toHaveLength(count);
      expect(angles[0]).toBe(-angles[count - 1]);
      for (let i = 1; i < count; i++)
        expect(angles[i] - angles[i - 1]).toBeGreaterThan(17);
    }
  });
  it("turn with the focus once there are more than fit", () => {
    for (const count of [10, 100])
      for (const focus of [0, 4, count - 1]) {
        const shown = stations(count, focus);
        expect(shown).toHaveLength(9);
        expect(shown.find((s) => s.angle === 0)!.index).toBe(focus);
        expect(new Set(shown.map((s) => s.index)).size).toBe(9);
        expect(shown.every((s) => s.index >= 0 && s.index < count)).toBe(true);
      }
  });
});

it("the ring runs clockwise and its open end belongs to the nearer side", () => {
  const at = (x: number, y: number) => ringValue(angleOf(x, y));
  expect(at(0, -1)).toBeCloseTo(0.5);
  expect(at(-1, 0)).toBeCloseTo(0.2);
  expect(at(1, 0)).toBeCloseTo(0.8);
  expect(at(-0.1, 1)).toBe(0);
  expect(at(0.1, 1)).toBe(1);
});

it("a drag past an end of the ring stays at that end", () => {
  const drag = (from: number, ...to: number[]) =>
    ringValue(to.reduce(follow, from));
  expect(drag(130, 160, -170, -140, -100)).toBe(1);
  expect(drag(-130, -160, 170, 140, 100)).toBe(0);
  expect(drag(130, 160, -170, 160, 120)).toBeCloseTo(0.9);
  // Straight across the cover the knob goes to the pointer.
  expect(drag(-80, 85)).toBeCloseTo(235 / 300);
});

it("rules are listed in the order they are tried", () => {
  const play: Action = { kind: "play", playlist: null };
  const list = [
    rule({ kind: "app", value: "A" }, play, { id: "low", priority: 1 }),
    rule({ kind: "app", value: "B" }, play, { id: "high", priority: 90 }),
    rule({ kind: "app", value: "C" }, { kind: "pause" }, { id: "pause" }),
  ];
  expect(list.sort(byOrder).map((r) => r.id)).toEqual(["pause", "high", "low"]);
});

it("a rule reads as a sentence in both languages", () => {
  const song: Action = {
    kind: "play",
    playlist: "https://music.youtube.com/watch?v=abcdefghijk",
    trackLabel: "Gece · Mavi Hat",
  };
  const link: Action = { ...song, trackLabel: undefined };
  const apps = (...names: string[]): Matcher => ({
    kind: "apps",
    value: names.map(app),
  });
  setLanguage("tr");
  expect(ruleSentence(rule(apps("Cursor"), song))).toBe("Cursor açılınca Gece");
  expect(ruleMusic(rule(apps("Cursor"), song)).artist).toBe("Mavi Hat");
  expect(ruleSubject(apps("Xcode", "Code"))).toBe("Xcode veya Code");
  expect(ruleSubject(apps("Xcode", "Code", "Word"))).toBe(
    "Xcode ve 2 uygulama daha",
  );
  expect(
    ruleSentence(rule({ kind: "fileExtension", value: "pdf" }, link)),
  ).toBe("PDF açılınca Bağlantıdaki müzik");
  expect(
    ruleSentence(
      rule(
        { kind: "domain", value: "github.com" },
        { kind: "play", playlist: null },
      ),
    ),
  ).toBe("github.com açılınca müzik devam eder");
  setLanguage("en");
  expect(ruleSentence(rule(apps("Cursor"), song))).toBe(
    "When Cursor opens, Gece",
  );
  expect(ruleSentence(rule(apps("Zoom"), { kind: "pause" }))).toBe(
    "When Zoom opens, the music stops",
  );
  expect(ruleApp(apps("Xcode"))).toBe("com.Xcode");
  expect(ruleApp({ kind: "domain", value: "github.com" })).toBeNull();
});
