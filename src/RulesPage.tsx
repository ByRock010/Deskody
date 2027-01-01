import { useRef, useState } from "react";
import { Search } from "lucide-react";
import { api } from "./bridge";
import { byOrder } from "./dialMath";
import { activityMessage, t, useLanguage } from "./i18n";
import { AppMark, Cover, ruleCover, type Pictures } from "./RuleArt";
import { ruleMusic, ruleSentence } from "./ruleText";
import { matcherLabel, parseImport, targetsSpotify } from "./settings";
import { Toggle } from "./Toggle";
import type { Rule, Settings, Snapshot } from "./types";

export function RulesPage({
  snapshot,
  draft,
  icons,
  covers,
  busy,
  onNew,
  onEdit,
  onToggle,
  onImport,
  execute,
}: {
  snapshot: Snapshot;
  draft: Settings;
  icons: Pictures;
  covers: Pictures;
  busy: boolean;
  onNew: () => void;
  onEdit: (rule: Rule) => void;
  onToggle: (rule: Rule, enabled: boolean) => void;
  onImport: (rules: Rule[]) => void;
  execute: (work: () => Promise<unknown>, success?: string) => Promise<boolean>;
}) {
  const language = useLanguage();
  const [query, setQuery] = useState("");
  const fileInput = useRef<HTMLInputElement>(null);
  const { status, permissions } = snapshot;
  const wanted = query.toLocaleLowerCase(language).trim();
  const rules = draft.rules
    .filter((rule) =>
      `${rule.name} ${matcherLabel(rule.matcher)} ${ruleSentence(rule)} ${ruleMusic(rule).artist}`
        .toLocaleLowerCase(language)
        .includes(wanted),
    )
    .sort(byOrder);

  const importRules = (file: File) =>
    execute(async () => {
      if (file.size > 100000)
        throw new Error(t("Dosya 100 KB sınırını aşıyor."));
      const imported = parseImport(await file.text());
      if (draft.rules.length + imported.length > 100)
        throw new Error(t("Toplam en fazla 100 kural eklenebilir."));
      onImport([...draft.rules, ...imported]);
    }, t("Kurallar eklendi. Değişiklikleri kaydedin."));
  const exportRules = () => {
    const blob = new Blob([JSON.stringify(draft.rules, null, 2)], {
      type: "application/json",
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = "deskody-rules.json";
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  };

  return (
    <div className="column">
      <div className="heading">
        <h1>{t("Kurallar")}</h1>
        <label className="quiet-search">
          <Search size={16} aria-hidden="true" />
          <input
            type="search"
            aria-label={t("Kural ara")}
            placeholder={t("Ara")}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
          />
        </label>
        <button
          className="quiet"
          disabled={busy}
          onClick={() => fileInput.current?.click()}
        >
          {t("İçe aktar")}
        </button>
        <button className="quiet" onClick={exportRules}>
          {t("Dışa aktar")}
        </button>
        <button className="button primary" onClick={onNew}>
          {t("Yeni kural")}
        </button>
        <input
          ref={fileInput}
          type="file"
          accept="application/json,.json"
          hidden
          onChange={(event) => {
            const file = event.target.files?.[0];
            if (file) void importRules(file);
            event.target.value = "";
          }}
        />
      </div>

      <ul className="rules">
        {rules.map((rule) => {
          const active = status.enabled && status.activeRule === rule.id;
          const { title, artist } = ruleMusic(rule);
          const detail = !rule.enabled
            ? t("Kapalı")
            : active
              ? rule.action.kind === "play" && status.player?.playing
                ? t("Şu an çalıyor")
                : t("Şu an etkin")
              : rule.action.kind === "pause"
                ? ""
                : title
                  ? artist
                  : t("Şarkı seçilmedi");
          return (
            <li
              key={rule.id}
              className={`rule ${active ? "rule-active" : ""} ${rule.enabled ? "" : "rule-off"}`}
            >
              <button
                className="rule-open"
                aria-label={t("{} düzenle", rule.name)}
                aria-describedby={`rule-${rule.id}`}
                title={rule.name}
                onClick={() => onEdit(rule)}
              >
                <span className="pair">
                  <AppMark rule={rule} icons={icons} />
                  <Cover rule={rule} image={ruleCover(rule, covers)} />
                </span>
                <span className="rule-text" id={`rule-${rule.id}`}>
                  <strong>{ruleSentence(rule)}</strong>
                  {detail && <small>{detail}</small>}
                </span>
              </button>
              <Toggle
                checked={rule.enabled}
                label={t("{} kuralı", rule.name)}
                disabled={busy}
                onChange={(enabled) => onToggle(rule, enabled)}
              />
            </li>
          );
        })}
      </ul>
      {!rules.length && (
        <div className="empty">
          <h2>{query ? t("Eşleşen kural yok") : t("İlk kuralını ekle")}</h2>
          <p>
            {query
              ? t("Farklı bir kelimeyle aramayı dene.")
              : t("Bir uygulama ve ona bir müzik seç")}
          </p>
        </div>
      )}

      <p className="aside">
        {draft.pauseOnOtherAudio
          ? t("Video, arama veya başka medya başlayınca müzik durur.")
          : t("YouTube veya Netflix videosu başlayınca müzik durur.")}{" "}
        {rules.length > 1 && t("Birden çok kural uyarsa üstteki çalışır.")}
      </p>

      <details className="aside why-not" aria-label={t("Neden çalmadı?")}>
        <summary>{t("Neden çalmadı?")}</summary>
        <p>
          {!status.enabled
            ? t("Otomasyon kapalı.")
            : t(status.error) ||
              (status.manualOverride
                ? t("Müzik elle duraklatıldı; otomasyon bekliyor.")
                : status.activeRule
                  ? status.decision
                  : t(status.decision))}
        </p>
        <dl>
          <dt>{t("Kontrol edilen oynatıcı")}</dt>
          <dd>
            {status.player?.name ||
              (draft.targetPlayer
                ? t("{} · bulunamadı", draft.targetPlayer)
                : t("Oynatıcı seçilmedi"))}
          </dd>
          <dt>{t("Son çalışma uygulaması")}</dt>
          <dd>
            {status.lastContext?.app || t("Henüz algılanmadı")}{" "}
            {status.lastContext?.appId && (
              <code>{status.lastContext.appId}</code>
            )}
          </dd>
          <dt>{t("Pencere / dosya / sekme")}</dt>
          <dd>
            {status.lastContext?.document ||
              status.lastContext?.url ||
              status.lastContext?.title ||
              t("Okunamadı")}
          </dd>
          <dt>{t("Son kural olayı")}</dt>
          <dd>
            {activityMessage(
              status.activity.find((item) => item.message.includes("→")),
            ) || t("Henüz bir kural uygulanmadı")}
          </dd>
        </dl>
        {permissions.platform === "macOS" && !permissions.accessibility && (
          <p className="form-error">
            {t(
              "Pencere başlığı ve PDF dosyalarını algılamak için Ayarlar’dan Erişilebilirlik izni verin. Uygulama adı kuralları bu izin olmadan da çalışır.",
            )}
          </p>
        )}
        {!targetsSpotify(draft) && (
          <p>
            {t(
              "Bağlantılar yalnızca kendi müzik kaynağında kullanılır. Boş alan seçili oynatıcının mevcut müziğini devam ettirir.",
            )}
          </p>
        )}
        <button
          className="text-button"
          disabled={busy}
          onClick={() => void execute(api.refresh)}
        >
          {t("Durumu yenile")}
        </button>
      </details>
    </div>
  );
}
