import { useEffect, useMemo, useState } from "react";
import { AppWindow, File, Globe2, Pause } from "lucide-react";
import { api } from "./bridge";
import { ruleApp, ruleSubject } from "./ruleText";
import type { Rule } from "./types";

export type Pictures = Record<string, string>;

/** The five bars of the logo. */
export function Bars() {
  return (
    <svg className="bars" viewBox="0 0 100 100" aria-hidden="true">
      {[17, 36, 52, 29, 15].map((height, i) => (
        <rect
          key={i}
          x={29.75 + i * 9}
          y={50 - height / 2}
          width="4.5"
          height={height}
          rx="2.25"
        />
      ))}
    </svg>
  );
}

// Icons do not change while Deskody runs; a missing one is not asked for again.
const icons = new Map<string, string | null>();
/** Icons of the applications in these rules, by the value the rule holds. */
export function useIcons(rules: Rule[]): Pictures {
  const [, refresh] = useState(0);
  const wanted = useMemo(
    () =>
      [
        ...new Set(
          rules.flatMap((rule) =>
            rule.matcher.kind === "apps"
              ? rule.matcher.value.slice(0, 2).map((app) => app.id)
              : (ruleApp(rule.matcher) ?? []),
          ),
        ),
      ].join("\n"),
    [rules],
  );
  useEffect(() => {
    const missing = wanted.split("\n").filter((id) => id && !icons.has(id));
    if (!missing.length) return;
    let active = true;
    void api
      .icons(missing)
      .then((found) => {
        for (const id of missing) icons.set(id, found[id] ?? null);
        if (active) refresh((n) => n + 1);
      })
      .catch(() => undefined);
    return () => {
      active = false;
    };
  }, [wanted]);
  return Object.fromEntries(
    wanted.split("\n").flatMap((id) => {
      const icon = icons.get(id);
      return icon ? [[id, icon]] : [];
    }),
  );
}
/** Covers of the saved rules. `playing` changes when a rule's own music starts. */
export function useCovers(rules: Rule[], playing: string): Pictures {
  const [covers, setCovers] = useState<Pictures>({});
  const music = rules
    .map((r) => (r.action.kind === "play" && r.action.playlist) || "")
    .join("\n");
  useEffect(() => {
    let active = true;
    const read = () =>
      void api
        .covers()
        .then((next) => active && setCovers(next))
        .catch(() => undefined);
    read();
    // The cover of music that just started is saved a moment later.
    const again = playing ? setTimeout(read, 3000) : undefined;
    return () => {
      active = false;
      clearTimeout(again);
    };
  }, [music, playing]);
  return covers;
}

/** The application, website or file a rule waits for. */
export function AppMark({ rule, icons }: { rule: Rule; icons: Pictures }) {
  const { matcher } = rule;
  if (matcher.kind === "domain" || matcher.kind === "fileExtension")
    return (
      <span className="mark glyph" aria-hidden="true">
        {matcher.kind === "domain" ? <Globe2 /> : <File />}
      </span>
    );
  if (matcher.kind === "title")
    return (
      <span className="mark glyph" aria-hidden="true">
        <AppWindow />
      </span>
    );
  const id = ruleApp(matcher) ?? "";
  const second = matcher.kind === "apps" ? matcher.value[1] : undefined;
  const one = (id: string, name: string, className: string) =>
    icons[id] ? (
      <img className={className} src={icons[id]} alt="" draggable={false} />
    ) : (
      <span className={`${className} letter`}>
        {Array.from(name.trim())[0]?.toLocaleUpperCase() ?? "?"}
      </span>
    );
  return (
    <span className="mark" aria-hidden="true">
      {second && one(second.id, second.name, "mark-behind")}
      {one(id, ruleSubject(matcher), "mark-front")}
    </span>
  );
}
/** The music a rule starts, as a disc. */
export function Cover({
  rule,
  image,
}: {
  rule?: Rule | null;
  image?: string | null;
}) {
  const [failed, setFailed] = useState("");
  return (
    <span className="cover" aria-hidden="true">
      {rule?.action.kind === "pause" ? (
        <Pause fill="currentColor" strokeWidth={0} />
      ) : image && image !== failed && image.startsWith("data:image/") ? (
        <img
          src={image}
          alt=""
          draggable={false}
          onError={() => setFailed(image)}
        />
      ) : (
        <Bars />
      )}
    </span>
  );
}
export function ruleCover(rule: Rule, covers: Pictures): string | undefined {
  return rule.action.kind === "play" && rule.action.playlist
    ? covers[rule.action.playlist]
    : undefined;
}
