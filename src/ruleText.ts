import { t } from "./i18n";
import type { Matcher, Rule } from "./types";

/** What a rule waits for, as people call it. */
export function ruleSubject(matcher: Matcher): string {
  switch (matcher.kind) {
    case "apps": {
      const [first, second, ...rest] = matcher.value.map((app) => app.name);
      if (!second) return first ?? "";
      return rest.length
        ? t("{} ve {} uygulama daha", first, String(rest.length + 1))
        : `${first} ${t("veya")} ${second}`;
    }
    case "fileExtension":
      return matcher.value.toUpperCase();
    case "title":
      return `“${matcher.value}”`;
    default:
      return matcher.value;
  }
}
/** The chosen music; the label of a search result holds title and artist. */
export function ruleMusic(rule: Rule): { title: string; artist: string } {
  if (rule.action.kind === "pause") return { title: "", artist: "" };
  const [title, ...artist] = (rule.action.trackLabel ?? "").split(" · ");
  return {
    title: title || (rule.action.playlist ? t("Bağlantıdaki müzik") : ""),
    artist: artist.join(" · "),
  };
}
export function ruleSentence(rule: Rule): string {
  const subject = ruleSubject(rule.matcher);
  if (rule.action.kind === "pause")
    return t("{} açılınca müzik durur", subject);
  const { title } = ruleMusic(rule);
  return title
    ? t("{} açılınca {}", subject, title)
    : t("{} açılınca müzik devam eder", subject);
}
/** The value icons are looked up by, or null for websites, files and titles. */
export function ruleApp(matcher: Matcher): string | null {
  if (matcher.kind === "app") return matcher.value;
  return matcher.kind === "apps" ? (matcher.value[0]?.id ?? null) : null;
}
