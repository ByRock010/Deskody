import { useEffect, useRef, useState } from "react";
import { Check, CircleAlert, X } from "lucide-react";
import { api, desktop, dragArea } from "./bridge";
import { Dial } from "./Dial";
import { HistoryPage } from "./HistoryPage";
import { setLanguage, t, useLanguage } from "./i18n";
import { Onboarding } from "./Onboarding";
import { Bars, useCovers, useIcons } from "./RuleArt";
import { RuleEditor } from "./RuleEditor";
import { RulesPage } from "./RulesPage";
import { mergeQuickChanges, targetsSpotify } from "./settings";
import { SettingsPage, type Section } from "./SettingsPage";
import { Toggle } from "./Toggle";
import type {
  Context,
  NotchChange,
  Rule,
  Settings,
  Snapshot,
  TransportRequest,
  UpdateStatus,
} from "./types";
import { UpdateBanner } from "./UpdateBanner";

const pages = {
  now: "Şimdi",
  rules: "Kurallar",
  history: "Geçmiş",
  settings: "Ayarlar",
} as const;
type Page = keyof typeof pages;
const none: Rule[] = [];

export default function App() {
  useLanguage();
  const [snapshot, setSnapshot] = useState<Snapshot | null>(null);
  const [draft, setDraft] = useState<Settings | null>(null);
  const [page, setPage] = useState<Page>("now");
  const [editing, setEditing] = useState<Rule | null>(null);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<{
    message: string;
    error: boolean;
  } | null>(null);
  const [section, setSection] = useState<Section>("source");
  const dirtyRef = useRef(false);
  const settingsRef = useRef<Settings | null>(null);
  const [update, setUpdate] = useState<UpdateStatus | null>(null);
  const installUpdate = useRef(() => {});
  installUpdate.current = () => {
    if (!update || update.phase !== "idle") return;
    if (dirtyRef.current || editing) {
      setNotice({
        message: "Güncellemeden önce değişikliklerini kaydet ya da vazgeç.",
        error: true,
      });
      return;
    }
    void api
      .installUpdate()
      .catch((error) => setNotice({ message: String(error), error: true }));
  };

  useEffect(() => {
    let active = true;
    let unsubscribe: (() => void) | undefined;
    const update = (next: Snapshot) => {
      if (!active) return;
      setLanguage(next.settings.language);
      setSnapshot(next);
      const previous = settingsRef.current;
      settingsRef.current = next.settings;
      setDraft((current) =>
        !dirtyRef.current || !current || !previous
          ? next.settings
          : mergeQuickChanges(current, previous, next.settings),
      );
      setEditing((current) => {
        if (!current || !previous) return current;
        const before = previous.rules.find((r) => r.id === current.id);
        const after = next.settings.rules.find((r) => r.id === current.id);
        return before && after && before.enabled !== after.enabled
          ? { ...current, enabled: after.enabled }
          : current;
      });
    };
    void api
      .subscribe(update)
      .then((fn) => {
        if (!active) fn();
        else unsubscribe = fn;
      })
      .catch((error) => {
        if (active) setNotice({ message: String(error), error: true });
      });
    void api
      .snapshot()
      .then(update)
      .catch((error) => {
        if (active) setNotice({ message: String(error), error: true });
      });
    return () => {
      active = false;
      unsubscribe?.();
    };
  }, []);
  useEffect(() => {
    let active = true;
    const stops: (() => void)[] = [];
    const listening = [
      api.onUpdate((status) => active && setUpdate(status)),
      api.onUpdateRequest(() => active && installUpdate.current()),
    ];
    for (const stop of listening)
      void stop
        .then((fn) => (active ? stops.push(fn) : fn()))
        .catch(() => undefined);
    // An event that arrived in the meantime is newer than this answer.
    void api
      .updateStatus()
      .then((status) => active && setUpdate((current) => current ?? status))
      .catch(() => undefined);
    return () => {
      active = false;
      stops.forEach((stop) => stop());
    };
  }, []);
  useEffect(() => {
    if (!notice || notice.error) return;
    const timer = setTimeout(() => setNotice(null), 4500);
    return () => clearTimeout(timer);
  }, [notice]);

  const change = (patch: Partial<Settings>) => {
    dirtyRef.current = true;
    setDraft((current) => (current ? { ...current, ...patch } : current));
  };
  const execute = async (work: () => Promise<unknown>, success?: string) => {
    setBusy(true);
    try {
      await work();
      if (success) setNotice({ message: success, error: false });
      return true;
    } catch (error) {
      setNotice({ message: String(error), error: true });
      return false;
    } finally {
      setBusy(false);
    }
  };
  // A seek leaves the window usable. One made while another runs replaces any that still waits.
  const nextSeek = useRef<TransportRequest | null>(null);
  const seeking = useRef<Promise<boolean> | null>(null);
  const transport = (request: TransportRequest) => {
    if (request.action.kind !== "seek") {
      nextSeek.current = null;
      return execute(() => api.transport(request));
    }
    nextSeek.current = request;
    seeking.current ??= (async () => {
      let done = true;
      while (nextSeek.current) {
        const seek = nextSeek.current;
        nextSeek.current = null;
        try {
          await api.transport(seek);
          done = true;
        } catch (error) {
          done = false;
          setNotice({ message: String(error), error: true });
        }
      }
      seeking.current = null;
      return done;
    })();
    return seeking.current;
  };
  const save = async (value = draft) => {
    if (!value) return false;
    dirtyRef.current = true;
    return execute(
      async () => {
        const settings = await api.save(value);
        dirtyRef.current = false;
        setDraft(settings);
        setSnapshot((s) => (s ? { ...s, settings } : s));
      },
      desktop
        ? t("Ayarlar kaydedildi")
        : t("Önizleme ayarları bu tarayıcıya kaydedildi"),
    );
  };
  const changeLanguage = async (language: "en" | "tr") => {
    await execute(async () => {
      const previous = settingsRef.current;
      const settings = await api.quickChange({ kind: "language", language });
      settingsRef.current = settings;
      setLanguage(settings.language);
      setSnapshot((s) => (s ? { ...s, settings } : s));
      setDraft((current) =>
        current && previous
          ? mergeQuickChanges(current, previous, settings)
          : settings,
      );
    });
  };
  const changeNotch = async (change: NotchChange) => {
    await execute(async () => {
      const previous = settingsRef.current;
      const settings = await api.quickChange(change);
      settingsRef.current = settings;
      setSnapshot((s) => (s ? { ...s, settings } : s));
      setDraft((current) =>
        current && previous
          ? mergeQuickChanges(current, previous, settings)
          : settings,
      );
    });
  };
  const newRule = (app?: Context | null) =>
    setEditing({
      id: crypto.randomUUID(),
      name: app?.app ?? "",
      enabled: true,
      priority: 50,
      matcher: {
        kind: "apps",
        value: app
          ? [{ id: app.appId || app.app, name: app.app, aliases: [] }]
          : [],
      },
      action: { kind: "play", playlist: null },
    });
  const dirty =
    draft &&
    snapshot &&
    JSON.stringify(draft) !== JSON.stringify(snapshot.settings);
  const rules = draft?.rules ?? none;
  const icons = useIcons(rules);
  const covers = useCovers(
    snapshot?.settings.rules ?? none,
    (snapshot?.status.keep?.kept && snapshot.status.activeRule) || "",
  );

  if (!snapshot || !draft)
    return (
      <div className="loading">
        <Bars />
        <h1>Deskody</h1>
        <p>{t(notice?.message) || t("Yükleniyor…")}</p>
        {notice && (
          <button className="button" onClick={() => location.reload()}>
            {" "}
            {t("Yeniden dene")}{" "}
          </button>
        )}
      </div>
    );
  if (!snapshot.settings.onboardingDone)
    return (
      <Onboarding
        snapshot={snapshot}
        onSettings={(settings) => {
          settingsRef.current = settings;
          setLanguage(settings.language);
          setDraft(settings);
          setSnapshot((s) => (s ? { ...s, settings } : s));
        }}
      />
    );
  const { status, permissions } = snapshot;
  const drag = dragArea(permissions.platform);
  const edit = (rule: Rule) => setEditing(structuredClone(rule));
  const openSettings = (next: Section) => {
    setSection(next);
    setPage("settings");
  };

  return (
    <div className="window">
      <header className="top" {...drag}>
        <nav aria-label={t("Ana menü")} {...drag}>
          {(Object.keys(pages) as Page[]).map((id) => (
            <button
              key={id}
              aria-current={page === id ? "page" : undefined}
              onClick={() => setPage(id)}
            >
              {t(pages[id])}
            </button>
          ))}
        </nav>
        <div className="top-switch" {...drag}>
          <span aria-hidden="true">{t("Otomasyon")}</span>
          <Toggle
            checked={draft.enabled}
            label={t("Otomasyonu etkinleştir")}
            disabled={busy || !desktop}
            onChange={(enabled) => void save({ ...draft, enabled })}
          />
        </div>
      </header>

      <div className="lines">
        {!desktop && (
          <p className="line">
            {t(
              "Web önizlemesi · Müzik ve pencere algılama, masaüstü uygulamasında çalışır.",
            )}
          </p>
        )}
        <UpdateBanner
          status={update}
          onInstall={() => installUpdate.current()}
        />
        {status.error && (
          <div className="line line-error" role="alert">
            <CircleAlert size={16} aria-hidden="true" />
            <span>{t(status.error)}</span>
            <button
              className="text-button"
              onClick={() => openSettings("source")}
            >
              {t("Ayarlar")}
            </button>
          </div>
        )}
      </div>

      <main className={`page page-${page}`} key={page}>
        {page === "now" && (
          <Dial
            snapshot={snapshot}
            rules={rules}
            icons={icons}
            covers={covers}
            busy={busy}
            onMedia={(action) => void execute(() => api.media(action))}
            onTransport={transport}
            onLike={(player, liked) =>
              void execute(() =>
                api.like(player.id, player.trackId ?? "", liked),
              )
            }
            onSave={(player, playlist) =>
              void execute(
                () =>
                  api.saveToPlaylist(
                    player.id,
                    player.trackId ?? "",
                    playlist.id,
                  ),
                t("“{}” listesine kaydedildi", playlist.title),
              )
            }
            onEdit={edit}
            onAdd={(forThis) => newRule(forThis ? status.lastContext : null)}
            onOpenSource={() => void execute(api.openSource)}
            onSettings={() =>
              openSettings(
                targetsSpotify(draft) || status.bridgeConnected
                  ? "source"
                  : "browser",
              )
            }
          />
        )}
        {page === "rules" && (
          <RulesPage
            snapshot={snapshot}
            draft={draft}
            icons={icons}
            covers={covers}
            busy={busy}
            onNew={() => newRule()}
            onEdit={edit}
            onToggle={(rule, enabled) =>
              void save({
                ...draft,
                rules: draft.rules.map((r) =>
                  r.id === rule.id ? { ...r, enabled } : r,
                ),
              })
            }
            onImport={(rules) => change({ rules })}
            execute={execute}
          />
        )}
        {page === "history" && (
          <HistoryPage
            entries={status.activity}
            rules={rules}
            icons={icons}
            covers={covers}
          />
        )}
        {page === "settings" && (
          <SettingsPage
            snapshot={snapshot}
            draft={draft}
            section={section}
            busy={busy}
            dirty={!!dirty}
            update={update}
            onSection={setSection}
            onUpdate={setUpdate}
            onNotice={(message) => setNotice({ message, error: false })}
            change={change}
            changeNotch={changeNotch}
            changeLanguage={changeLanguage}
            execute={execute}
          />
        )}
      </main>

      {dirty && (
        <div className="save-bar">
          <span>{t("Kaydedilmemiş değişiklikler")}</span>
          <button
            className="text-button"
            disabled={busy}
            onClick={() => {
              dirtyRef.current = false;
              setDraft(snapshot.settings);
            }}
          >
            {t("Vazgeç")}
          </button>
          <button
            className="button primary"
            disabled={busy}
            onClick={() => void save()}
          >
            {busy ? t("Kaydediliyor…") : t("Değişiklikleri kaydet")}
          </button>
        </div>
      )}
      {notice && (
        <div
          className={`toast ${notice.error ? "toast-error" : ""}`}
          role={notice.error ? "alert" : "status"}
        >
          {notice.error ? <CircleAlert size={18} /> : <Check size={18} />}
          <span>{t(notice.message)}</span>
          <button
            className="icon-button"
            aria-label={t("Bildirimi kapat")}
            onClick={() => setNotice(null)}
          >
            <X size={15} />
          </button>
        </div>
      )}
      {editing && (
        <RuleEditor
          rule={editing}
          source={
            targetsSpotify(draft)
              ? "spotify"
              : draft.targetPlayer === "browser:music.youtube.com"
                ? "youtubeMusic"
                : null
          }
          busy={busy}
          lastApp={status.lastContext}
          onClose={() => setEditing(null)}
          onSave={async (rule) => {
            const saved = await save({
              ...draft,
              rules: draft.rules.some((r) => r.id === rule.id)
                ? draft.rules.map((r) => (r.id === rule.id ? rule : r))
                : [...draft.rules, rule],
            });
            if (saved) setEditing(null);
            return saved;
          }}
          onDelete={
            draft.rules.some((r) => r.id === editing.id)
              ? async () => {
                  const saved = await save({
                    ...draft,
                    rules: draft.rules.filter((r) => r.id !== editing.id),
                  });
                  if (saved) setEditing(null);
                }
              : undefined
          }
        />
      )}
    </div>
  );
}
