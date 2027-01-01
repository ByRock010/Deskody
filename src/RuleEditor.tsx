import { useEffect, useRef, useState } from "react";
import type { FormEvent } from "react";
import { Check, Trash2, X } from "lucide-react";
import { ApplicationPicker } from "./ApplicationPicker";
import { api } from "./bridge";
import { t } from "./i18n";
import { validateMusicLink, validateRule } from "./settings";
import { TrackPicker } from "./TrackPicker";
import type { Rule, Snapshot, TrackSource } from "./types";

export function RuleEditor({
  rule,
  source,
  busy,
  lastApp,
  onClose,
  onSave,
  onDelete,
}: {
  rule: Rule;
  source: TrackSource | null;
  busy: boolean;
  lastApp?: Snapshot["status"]["context"] | null;
  onClose: () => void;
  onSave: (rule: Rule) => Promise<boolean>;
  onDelete?: () => void;
}) {
  const [value, setValue] = useState(rule);
  const [error, setError] = useState("");
  const cover = useRef<{ music: string; artwork: string } | null>(null);
  const dialog = useRef<HTMLDialogElement>(null);
  const linkDetails = useRef<HTMLDetailsElement>(null);
  const savedSource =
    value.action.kind === "play" &&
    value.action.playlist?.startsWith("https://music.youtube.com/")
      ? "youtubeMusic"
      : "spotify";
  useEffect(() => {
    const node = dialog.current;
    node?.showModal();
    return () => node?.close();
  }, []);
  const submit = async (event: FormEvent) => {
    event.preventDefault();
    const next: Rule = {
      ...value,
      name: value.name.trim(),
      matcher:
        value.matcher.kind === "apps"
          ? value.matcher
          : { ...value.matcher, value: value.matcher.value.trim() },
      action:
        value.action.kind === "play"
          ? { ...value.action, playlist: value.action.playlist?.trim() || null }
          : value.action,
    };
    const issue = validateRule(next);
    if (issue) {
      if (
        next.action.kind === "play" &&
        next.action.playlist &&
        validateMusicLink(next.action.playlist) === issue &&
        linkDetails.current
      ) {
        linkDetails.current.open = true;
        linkDetails.current.querySelector("input")?.focus();
      }
      setError(issue);
      return;
    }
    setError("");
    const picked = cover.current;
    // First, so the cover is there when the list shows the saved rule.
    if (
      picked &&
      next.action.kind === "play" &&
      next.action.playlist === picked.music
    )
      await api.keepCover(picked.music, picked.artwork).catch(() => undefined);
    if (!(await onSave(next)))
      setError(
        t("Kural kaydedilemedi. Düzenlemen korunuyor; tekrar deneyebilirsin."),
      );
  };
  return (
    <dialog
      ref={dialog}
      onCancel={(e) => {
        if (busy) e.preventDefault();
        else onClose();
      }}
      className="rule-dialog"
      onClick={(e) => {
        if (!busy && e.target === dialog.current) onClose();
      }}
    >
      <form onSubmit={submit}>
        <fieldset disabled={busy} className="rule-fields">
          <div className="section-title">
            <div>
              <h2>{onDelete ? t("Kuralı düzenle") : t("Yeni kural")}</h2>
            </div>
            <button
              type="button"
              className="icon-button"
              aria-label={t("Kapat")}
              onClick={onClose}
            >
              <X size={20} />
            </button>
          </div>
          <label className="field">
            {" "}
            {t("Kural adı")}{" "}
            <input
              autoFocus
              required
              maxLength={120}
              placeholder={t("Ör. Derin çalışma")}
              value={value.name}
              onChange={(e) => setValue({ ...value, name: e.target.value })}
            />
          </label>
          <div className="field-grid">
            <label className="field">
              {" "}
              {t("Şu bağlamda")}{" "}
              <select
                value={
                  value.matcher.kind === "app" ? "apps" : value.matcher.kind
                }
                onChange={(e) =>
                  setValue({
                    ...value,
                    matcher:
                      e.target.value === "apps"
                        ? { kind: "apps", value: [] }
                        : {
                            kind: e.target.value as
                              "domain" | "fileExtension" | "title",
                            value: "",
                          },
                  })
                }
              >
                <option value="apps">{t("Uygulamalar")}</option>
                <option value="domain">{t("Web sitesi")}</option>
                <option value="fileExtension">{t("Dosya uzantısı")}</option>
                <option value="title">{t("Pencere başlığı içerir")}</option>
              </select>
            </label>
            {value.matcher.kind !== "app" && value.matcher.kind !== "apps" && (
              <label className="field">
                {" "}
                {t("Eşleşme")}{" "}
                <input
                  required
                  maxLength={300}
                  placeholder={
                    value.matcher.kind === "domain"
                      ? "github.com"
                      : value.matcher.kind === "fileExtension"
                        ? "pdf"
                        : t("Proje adı")
                  }
                  value={value.matcher.value}
                  onChange={(e) =>
                    setValue({
                      ...value,
                      matcher: {
                        kind: value.matcher.kind as
                          "domain" | "fileExtension" | "title",
                        value: e.target.value,
                      },
                    })
                  }
                />
              </label>
            )}
          </div>
          {(value.matcher.kind === "app" || value.matcher.kind === "apps") && (
            <ApplicationPicker
              selected={
                value.matcher.kind === "apps"
                  ? value.matcher.value
                  : value.matcher.value
                    ? [
                        {
                          id: value.matcher.value,
                          name: value.matcher.value,
                          aliases: [],
                        },
                      ]
                    : []
              }
              onChange={(apps) => {
                setValue({ ...value, matcher: { kind: "apps", value: apps } });
                setError("");
              }}
              lastApp={lastApp}
            />
          )}
          <label className="field">
            {" "}
            {t("Müzik ne yapsın?")}{" "}
            <select
              value={value.action.kind}
              onChange={(e) =>
                setValue({
                  ...value,
                  action:
                    e.target.value === "pause"
                      ? { kind: "pause" }
                      : { kind: "play", playlist: null },
                })
              }
            >
              <option value="play">{t("Müziği çal")}</option>
              <option value="pause">{t("Müziği duraklat")}</option>
            </select>
          </label>
          {value.action.kind === "play" && (
            <>
              {source && (
                <TrackPicker
                  key={source}
                  source={source}
                  selected={
                    source === savedSource ? value.action.trackLabel : undefined
                  }
                  onSelect={(track, artwork) => {
                    cover.current =
                      track && artwork ? { music: track.url, artwork } : null;
                    if (linkDetails.current) linkDetails.current.open = false;
                    setValue({
                      ...value,
                      action: track
                        ? {
                            kind: "play",
                            playlist: track.url,
                            trackLabel: [track.title, track.artist]
                              .filter(Boolean)
                              .join(" · "),
                          }
                        : { kind: "play", playlist: null },
                    });
                    setError("");
                  }}
                />
              )}
              {value.action.trackLabel && source !== savedSource && (
                <p className="application-hint">
                  {value.action.trackLabel} ·{" "}
                  {t("Bu şarkı başka bir müzik kaynağına ait.")}
                </p>
              )}
              <details className="application-manual" ref={linkDetails}>
                <summary>
                  {value.action.playlist?.trim()
                    ? t("Bağlantıyı düzenle")
                    : t("Bağlantı yapıştır")}
                </summary>
                <label className="field">
                  {" "}
                  {t("Müzik bağlantısı")}{" "}
                  <span className="optional">{t("isteğe bağlı")}</span>
                  <input
                    placeholder={t("Boş bırak: mevcut müziği devam ettir")}
                    value={value.action.playlist ?? ""}
                    onChange={(e) => {
                      setError("");
                      setValue({
                        ...value,
                        action: {
                          kind: "play",
                          playlist: e.target.value || null,
                        },
                      });
                    }}
                  />
                  <small>
                    {source === "spotify"
                      ? t(
                          "Spotify şarkı, liste, albüm veya YouTube Music şarkı, liste, radyo, mix bağlantısı yapıştır. Bağlantı seçili müzik kaynağıyla eşleştiğinde kullanılır.",
                        )
                      : t(
                          "YouTube Music şarkı, liste, radyo veya mix bağlantısı yapıştır. Ayarlar’da YouTube Music kaynağı ve güncel tarayıcı eklentisi seçili olmalı. Spotify bağlantıları da kaydedilebilir.",
                        )}
                  </small>
                </label>
              </details>
            </>
          )}
          <label className="field">
            {" "}
            {t("Öncelik")}{" "}
            <input
              type="number"
              required
              min="0"
              max="999"
              step="1"
              value={value.priority}
              onChange={(e) =>
                setValue({ ...value, priority: Number(e.target.value) })
              }
            />
            <small>
              {" "}
              {t(
                "Yüksek değer önce uygulanır. Duraklatma kuralları her zaman öndedir.",
              )}{" "}
            </small>
          </label>
          {error && (
            <p className="form-error" role="alert">
              {t(error)}
            </p>
          )}
          <div className="dialog-actions">
            {onDelete && (
              <button
                type="button"
                className="text-button danger"
                onClick={onDelete}
              >
                <Trash2 size={15} /> {t("Sil")}{" "}
              </button>
            )}
            <button
              type="button"
              className="button secondary"
              onClick={onClose}
            >
              {" "}
              {t("Vazgeç")}{" "}
            </button>
            <button type="submit" className="button primary">
              <Check size={16} />
              {busy ? t("Kaydediliyor…") : t("Kuralı uygula")}
            </button>
          </div>
        </fieldset>
      </form>
    </dialog>
  );
}
