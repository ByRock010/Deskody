import { CircleAlert } from "lucide-react";
import { activityMessage, t, useLanguage } from "./i18n";
import { AppMark, Bars, Cover, ruleCover, type Pictures } from "./RuleArt";
import type { ActivityEntry, Rule } from "./types";

/** What Deskody did since it started; nothing of it is written to disk. */
export function HistoryPage({
  entries,
  rules,
  icons,
  covers,
}: {
  entries: ActivityEntry[];
  rules: Rule[];
  icons: Pictures;
  covers: Pictures;
}) {
  const language = useLanguage();
  return (
    <div className="column">
      <div className="heading">
        <h1>{t("Geçmiş")}</h1>
      </div>
      <ul className="rules">
        {entries.map((entry, index) => {
          const { playback } = entry;
          const rule = playback?.ruleName
            ? rules.find((r) => r.name === playback.reason)
            : undefined;
          const time = new Date(entry.time * 1000);
          return (
            <li className="rule" key={`${entry.time}-${index}`}>
              <span className="rule-open">
                <span className="pair">
                  {rule ? (
                    <>
                      <AppMark rule={rule} icons={icons} />
                      <Cover rule={rule} image={ruleCover(rule, covers)} />
                    </>
                  ) : (
                    <span className="cover" aria-hidden="true">
                      {entry.level === "error" ? <CircleAlert /> : <Bars />}
                    </span>
                  )}
                </span>
                <span className="rule-text">
                  {playback ? (
                    <>
                      <strong>{playback.app}</strong>
                      <small>
                        {playback.ruleName
                          ? playback.reason
                          : t(playback.reason)}
                        {", "}
                        {t(playback.action)}
                      </small>
                    </>
                  ) : (
                    <strong>{activityMessage(entry)}</strong>
                  )}
                </span>
              </span>
              <time dateTime={time.toISOString()}>
                {time.toLocaleTimeString(language, {
                  hour: "2-digit",
                  minute: "2-digit",
                })}
              </time>
            </li>
          );
        })}
      </ul>
      {!entries.length && (
        <div className="empty">
          <h2>{t("Henüz bir şey olmadı")}</h2>
          <p>{t("Bir kural çalışınca burada görünür.")}</p>
        </div>
      )}
      <p className="aside">
        {t(
          "Son 40 olay gösterilir. Diske kaydedilmez, Deskody kapanınca silinir.",
        )}
      </p>
    </div>
  );
}
