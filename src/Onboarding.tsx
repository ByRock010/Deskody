import { useEffect, useMemo, useRef, useState } from "react";
import {
  AudioLines,
  Check,
  CircleAlert,
  Copy,
  Disc3,
  ExternalLink,
  LoaderCircle,
  Music2,
  Search,
  X,
} from "lucide-react";
import { OnboardingStage, type StageSong } from "./OnboardingStage";
import {
  Permissions,
  SpotifyAccess,
  usePermissions,
} from "./OnboardingPermissions";
import { TrackPicker } from "./TrackPicker";
import { LoginStartRow } from "./LoginStartRow";
import { api, desktop, dragArea } from "./bridge";
import { t, useLanguage } from "./i18n";
import {
  firstRule,
  popularApplications,
  rulePlayed,
  sameApplication,
  withFirstRule,
} from "./firstRule";
import type {
  InstalledApplication,
  Rule,
  Settings,
  Snapshot,
  TrackResult,
} from "./types";
import "./onboarding.css";

const youtube = "browser:music.youtube.com";
const names = {
  welcome: "Tanışma",
  source: "Müzik kaynağı",
  rule: "İlk kural",
  try: "Deneme",
  extras: "İzinler",
  ready: "Hazır",
} as const;
type Step = keyof typeof names;

/** A guided start for first installations. Every step shows its result on the stage. */
export function Onboarding({
  snapshot,
  onSettings,
}: {
  snapshot: Snapshot;
  onSettings: (settings: Settings) => void;
}) {
  const language = useLanguage();
  const { settings, status, players, permissions } = snapshot;
  const [step, setStep] = useState<Step>("welcome");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [demo, setDemo] = useState(0);
  const [app, setApp] = useState<InstalledApplication | null>(null);
  const [track, setTrack] = useState<TrackResult | null>(null);
  const [rule, setRule] = useState<{ value: Rule; savedAt: number } | null>(
    null,
  );
  const [seen, setSeen] = useState(false);
  const [played, setPlayed] = useState(false);
  const heading = useRef<HTMLHeadingElement>(null);
  const moved = useRef(false);
  const cover = useRef<string | null>(null);

  const isYoutube =
    settings.provider === "system" && settings.targetPlayer === youtube;
  const source = isYoutube ? "youtubeMusic" : "spotify";
  const sourceName = isYoutube ? "YouTube Music" : "Spotify";
  const mac = permissions.platform === "macOS" || !desktop;
  // Outside macOS the Spotify app offers no way to pick a song without the Web API.
  const canPickSong = isYoutube || mac || settings.spotifyWeb;
  // Only macOS asks for consent; elsewhere there is nothing to decide.
  const flow = (Object.keys(names) as Step[]).filter(
    (name) => name !== "extras" || mac,
  );
  const position = flow.indexOf(step);
  const spotifyGrant = isYoutube
    ? undefined
    : permissions.grants?.find((g) => g.kind === "spotify");
  const extras = usePermissions(snapshot, onSettings);
  const player = isYoutube
    ? players.find((p) => p.id === youtube)
    : players.find((p) => p.id.toLowerCase().includes("spotify"));

  useEffect(() => {
    if (moved.current) heading.current?.focus();
    moved.current = true;
  }, [step]);

  // Automation is still off here, so ask for fresh player state while it is on screen.
  const observing = desktop && ["source", "try", "extras"].includes(step);
  useEffect(() => {
    if (!observing) return;
    const observe = () => void api.observeMedia().catch(() => {});
    observe();
    const timer = window.setInterval(observe, 4000);
    return () => window.clearInterval(timer);
  }, [observing]);

  // Remember what happened while the person was in the other application.
  useEffect(() => {
    if (step !== "try" || !rule) return;
    if (status.activeRule === rule.value.id) setSeen(true);
    if (rulePlayed(status, rule.value, rule.savedAt)) {
      setSeen(true);
      setPlayed(true);
    }
  }, [step, rule, status]);

  const run = async (work: () => Promise<unknown>) => {
    setBusy(true);
    setError("");
    try {
      await work();
      return true;
    } catch (e) {
      setError(String(e instanceof Error ? e.message : e));
      return false;
    } finally {
      setBusy(false);
    }
  };
  const save = (patch: Partial<Settings>) =>
    run(async () => onSettings(await api.save({ ...settings, ...patch })));
  const go = (next: Step) => {
    setError("");
    setStep(next);
  };
  const finish = () =>
    run(async () =>
      onSettings(await api.quickChange({ kind: "onboardingDone" })),
    );

  const chooseSource = async (next: "spotify" | "youtubeMusic") => {
    if (next === source) return;
    // Song search only accepts the source that is already saved.
    const saved = await save(
      next === "spotify"
        ? { provider: "spotify", targetPlayer: "" }
        : { provider: "system", targetPlayer: youtube, browserBridge: true },
    );
    if (saved) setTrack(null);
  };
  const saveRule = async () => {
    if (!app) return;
    const value = firstRule(settings.rules, rule?.value.id, app, track);
    const savedAt = Date.now() / 1000;
    if (track && cover.current)
      await api.keepCover(track.url, cover.current).catch(() => undefined);
    const saved = await save({
      enabled: true,
      rules: withFirstRule(settings.rules, value),
    });
    if (!saved) return;
    setRule({ value, savedAt });
    setSeen(false);
    setPlayed(false);
    go("try");
  };

  const demos = [
    {
      app: t("Kod"),
      scene: "code" as const,
      song: { title: t("Derin odak"), artist: t("Sözsüz, sakin") },
    },
    {
      app: t("Yazı"),
      scene: "write" as const,
      song: { title: t("Yağmurlu piyano"), artist: t("Yavaş ve hafif") },
    },
    {
      app: t("Tasarım"),
      scene: "design" as const,
      song: { title: t("Gün ışığı"), artist: t("Enerjik ritimler") },
    },
  ];
  const live: StageSong | null = player?.track
    ? { title: player.track, artist: player.artist, artwork: player.artwork }
    : null;
  const chosen: StageSong | null = track
    ? { title: track.title, artist: track.artist }
    : app
      ? { title: t("Kaldığın müzik"), artist: sourceName }
      : null;

  // A skipped rule has nothing to try.
  const previous = flow[position - 1];
  const back = previous === "try" && !rule ? "rule" : previous;
  const later =
    (step === "try" && !played) || (step === "extras" && !extras.done);

  const stage =
    step === "welcome" ? (
      <OnboardingStage
        apps={demos.map((d) => d.app)}
        active={demo}
        scene={demos[demo].scene}
        song={demos[demo].song}
        playing
        onPick={setDemo}
      />
    ) : step === "source" ? (
      <OnboardingStage
        apps={[sourceName]}
        active={0}
        scene="player"
        song={live}
        playing={player?.playing === true}
      />
    ) : step === "extras" ? (
      <OnboardingStage {...extras.stage} />
    ) : step === "ready" ? (
      <OnboardingStage
        apps={[app?.name ?? sourceName]}
        active={0}
        scene={app ? "code" : "player"}
        song={(played && live) || chosen || live}
        playing={!!rule}
        point={mac}
      />
    ) : (
      <OnboardingStage
        apps={["Deskody", ...(app ? [app.name] : [])]}
        active={app && (step === "rule" || seen) ? 1 : 0}
        waiting={step === "try" && !seen ? 1 : undefined}
        scene={app && (step === "rule" || seen) ? "code" : "empty"}
        song={step === "try" ? (played ? (live ?? chosen) : null) : chosen}
        playing={step === "rule" || played}
      />
    );

  return (
    <div className="onboarding">
      <header
        className={`onboarding-top ${desktop && mac ? "beside-lights" : ""}`}
        {...dragArea(permissions.platform)}
      >
        <div className="onboarding-brand">
          <AudioLines size={22} aria-hidden="true" />
          Deskody
        </div>
        {step !== "ready" && (
          <button
            type="button"
            className="onboarding-quiet"
            disabled={busy}
            onClick={() => void finish()}
          >
            {t("Tanıtımı atla")}
          </button>
        )}
      </header>

      <main className="onboarding-body">
        <section className="onboarding-copy" key={step}>
          {step === "welcome" && (
            <>
              <h1 ref={heading} tabIndex={-1}>
                {t("Uygulamaya göre müzik")}
              </h1>
              <p>
                {t(
                  "Bir uygulama için şarkı seç. O uygulamaya geçince Deskody onu çalar.",
                )}
              </p>
              <p className="onboarding-cue">
                {t("Dene: ekrandaki uygulamalara tıkla.")}
              </p>
              <div
                className="onboarding-language"
                role="group"
                aria-label={t("Uygulama dili")}
              >
                {(["en", "tr"] as const).map((value) => (
                  <button
                    type="button"
                    key={value}
                    aria-pressed={language === value}
                    disabled={busy}
                    onClick={() =>
                      void run(async () =>
                        onSettings(
                          await api.quickChange({
                            kind: "language",
                            language: value,
                          }),
                        ),
                      )
                    }
                  >
                    {value === "en" ? "English" : "Türkçe"}
                  </button>
                ))}
              </div>
            </>
          )}

          {step === "source" && (
            <>
              <h1 ref={heading} tabIndex={-1}>
                {t("Müziği nereden dinliyorsun?")}
              </h1>
              <div
                className="onboarding-sources"
                role="group"
                aria-label={t("Müzik kaynağı")}
              >
                <button
                  type="button"
                  aria-pressed={!isYoutube}
                  disabled={busy}
                  onClick={() => void chooseSource("spotify")}
                >
                  <Disc3 size={24} aria-hidden="true" />
                  <strong>Spotify</strong>
                  <span>{t("Bilgisayardaki uygulama")}</span>
                </button>
                <button
                  type="button"
                  aria-pressed={isYoutube}
                  disabled={busy}
                  onClick={() => void chooseSource("youtubeMusic")}
                >
                  <Music2 size={24} aria-hidden="true" />
                  <strong>YouTube Music</strong>
                  <span>{t("Tarayıcı ve eklenti")}</span>
                </button>
              </div>
              {isYoutube && !status.bridgeConnected && <BridgeGuide />}
              {spotifyGrant && !player && (
                <SpotifyAccess grant={spotifyGrant} />
              )}
              <Connection
                ready={
                  isYoutube ? !!player && status.bridgeConnected : !!player
                }
                error={player ? null : status.error}
                waiting={
                  isYoutube
                    ? status.bridgeConnected
                      ? t("YouTube Music sekmesini aç.")
                      : t("Eklenti bekleniyor…")
                    : mac
                      ? t("Spotify bekleniyor…")
                      : t("Spotify’ı aç.")
                }
                readyText={
                  live
                    ? t("{} bağlandı. Şu an: {}", sourceName, live.title)
                    : t("{} bağlandı.", sourceName)
                }
              />
            </>
          )}

          {step === "rule" && (
            <>
              <h1 ref={heading} tabIndex={-1}>
                {app
                  ? t("{} açılınca ne çalsın?", app.name)
                  : t("En çok hangi uygulamadasın?")}
              </h1>
              {!app ? (
                <AppChooser onChoose={setApp} />
              ) : (
                <>
                  <button
                    type="button"
                    className="onboarding-chosen"
                    onClick={() => setApp(null)}
                  >
                    {app.name}
                    <span>{t("Değiştir")}</span>
                  </button>
                  {canPickSong ? (
                    <TrackPicker
                      key={source}
                      source={source}
                      selected={
                        track
                          ? [track.title, track.artist]
                              .filter(Boolean)
                              .join(" · ")
                          : undefined
                      }
                      onSelect={(track, artwork) => {
                        setTrack(track);
                        cover.current = artwork ?? null;
                      }}
                    />
                  ) : (
                    <p className="onboarding-note">
                      {t(
                        "Bu sistemde Spotify şarkısı seçmek için Ayarlar’dan Web API bağlantısı gerekir. Kuralın şimdilik kaldığın müziği devam ettirir.",
                      )}
                    </p>
                  )}
                  {canPickSong && !track && (
                    <p className="onboarding-note">
                      {t("Şarkı seçmezsen kaldığın müzik devam eder.")}
                    </p>
                  )}
                </>
              )}
            </>
          )}

          {step === "try" && rule && app && (
            <>
              <h1 ref={heading} tabIndex={-1}>
                {played
                  ? t("Kural çalışıyor.")
                  : t("Şimdi {} uygulamasına geç.", app.name)}
              </h1>
              <p>
                {played
                  ? t(
                      "Başka bir uygulamaya geçip dönsen de şarkın baştan başlamaz.",
                    )
                  : t("Müzik iki üç saniye içinde başlar. Duyunca buraya dön.")}
              </p>
              <ol className="onboarding-checks" aria-live="polite">
                <CheckRow
                  done={seen}
                  text={
                    seen
                      ? t("{} algılandı", app.name)
                      : t("{} bekleniyor", app.name)
                  }
                />
                <CheckRow
                  done={played}
                  text={played ? t("Müzik başladı") : t("Müzik bekleniyor")}
                />
              </ol>
              {!played && spotifyGrant && spotifyGrant.state !== "granted" && (
                <SpotifyAccess grant={spotifyGrant} />
              )}
              {!played && (status.error || status.mediaInterrupted) && (
                <p className="onboarding-error" role="alert">
                  <CircleAlert size={16} aria-hidden="true" />
                  {status.error
                    ? t(status.error)
                    : t(
                        "Başka bir uygulama ses çalıyor. Durdurunca müziğin başlar.",
                      )}
                </p>
              )}
            </>
          )}

          {step === "extras" && (
            <Permissions model={extras} heading={heading} />
          )}

          {step === "ready" && (
            <>
              <h1 ref={heading} tabIndex={-1}>
                {rule
                  ? t("Kurulum tamamlandı.")
                  : t("Kuralını istediğin zaman ekle.")}
              </h1>
              <dl className="onboarding-facts">
                <div>
                  <dt>{t("Pencereyi kapatabilirsin")}</dt>
                  <dd>
                    {mac
                      ? t("Deskody menü çubuğunda çalışmaya devam eder.")
                      : t("Deskody sistem tepsisinde çalışmaya devam eder.")}
                  </dd>
                </div>
                {mac && (
                  <div>
                    <dt>{t("Fareni ekranın üst ortasına götür")}</dt>
                    <dd>{t("Çalan şarkı ve kontroller orada açılır.")}</dd>
                  </div>
                )}
                <div>
                  <dt>
                    {rule
                      ? t("Araya video veya arama girerse")
                      : t("Otomasyon şimdilik kapalı")}
                  </dt>
                  <dd>
                    {rule
                      ? t("Müziğin durur, bitince kaldığı yerden sürer.")
                      : t(
                          "Kurallar sayfasında kuralını ekle, sonra otomasyonu aç.",
                        )}
                  </dd>
                </div>
              </dl>
              <LoginStartRow />
            </>
          )}

          {error && (
            <p className="onboarding-error" role="alert">
              <CircleAlert size={16} aria-hidden="true" />
              {t(error)}
            </p>
          )}
        </section>
        {stage}
      </main>

      <footer className="onboarding-foot">
        <ol
          className="onboarding-progress"
          aria-label={t("Adım {} / {}", position + 1, flow.length)}
        >
          {flow.map((name, index) => (
            <li
              key={name}
              className={index <= position ? "reached" : ""}
              aria-current={index === position ? "step" : undefined}
            >
              {t(names[name])}
            </li>
          ))}
        </ol>
        <div className="onboarding-actions">
          {position > 0 && (
            <button
              type="button"
              className="onboarding-quiet"
              disabled={busy}
              onClick={() => go(back)}
            >
              {t("Geri")}
            </button>
          )}
          {step === "rule" && (
            <button
              type="button"
              className="onboarding-quiet"
              disabled={busy}
              onClick={() => go(flow[position + 2])}
            >
              {t("Sonra eklerim")}
            </button>
          )}
          <button
            type="button"
            className={`onboarding-next ${later ? "later" : ""}`}
            disabled={busy || (step === "rule" && !app)}
            onClick={() =>
              void (step === "rule"
                ? saveRule()
                : step === "ready"
                  ? finish()
                  : go(flow[position + 1]))
            }
          >
            {step === "welcome"
              ? t("Kuruluma başla")
              : step === "rule"
                ? t("Kuralı kaydet")
                : step === "try" && !played
                  ? t("Denemeden devam et")
                  : step === "extras" && !extras.done
                    ? t("Kalanları atla")
                    : step === "ready"
                      ? t("Bitir")
                      : t("Devam")}
          </button>
        </div>
      </footer>
    </div>
  );
}

function CheckRow({ done, text }: { done: boolean; text: string }) {
  return (
    <li className={done ? "done" : ""}>
      {done ? (
        <Check size={17} aria-hidden="true" />
      ) : (
        <LoaderCircle size={17} aria-hidden="true" />
      )}
      {text}
    </li>
  );
}

function Connection({
  ready,
  readyText,
  waiting,
  error,
}: {
  ready: boolean;
  readyText: string;
  waiting: string;
  error: string | null;
}) {
  return (
    <>
      <ul className="onboarding-checks" aria-live="polite">
        <CheckRow done={ready} text={ready ? readyText : waiting} />
      </ul>
      {!ready && error && (
        <p className="onboarding-error" role="alert">
          <CircleAlert size={16} aria-hidden="true" />
          {t(error)}
        </p>
      )}
    </>
  );
}

function BridgeGuide() {
  const [copied, setCopied] = useState(false);
  const [error, setError] = useState("");
  const attempt = async (work: () => Promise<unknown>) => {
    setError("");
    try {
      await work();
    } catch (e) {
      setError(String(e instanceof Error ? e.message : e));
    }
  };
  return (
    <ol className="onboarding-guide">
      <li>
        <button
          type="button"
          disabled={!desktop}
          onClick={() => void attempt(api.openExtensionPage)}
        >
          <ExternalLink size={14} aria-hidden="true" />
          {t("Eklentiyi ekle")}
        </button>
        {t("Chrome Web Mağazası açılır. Chrome, Edge veya Brave gerekir.")}
      </li>
      <li>
        <button
          type="button"
          disabled={!desktop}
          onClick={() =>
            void attempt(async () => {
              await navigator.clipboard.writeText(await api.token());
              setCopied(true);
            })
          }
        >
          {copied ? <Check size={14} /> : <Copy size={14} />}
          {copied ? t("Anahtar kopyalandı") : t("Anahtarı kopyala")}
        </button>
        {t("ve eklentinin simgesine tıklayıp yapıştır.")}
      </li>
      <li>{t("YouTube Music’i açıp bir şarkı başlat.")}</li>
      {error && (
        <li className="onboarding-guide-error" role="alert">
          {t(error)}
        </li>
      )}
    </ol>
  );
}

function AppChooser({
  onChoose,
}: {
  onChoose: (app: InstalledApplication) => void;
}) {
  const language = useLanguage();
  const [apps, setApps] = useState<InstalledApplication[] | null>(null);
  const [error, setError] = useState("");
  const [query, setQuery] = useState("");
  const [revision, setRevision] = useState(0);
  useEffect(() => {
    let stale = false;
    setError("");
    api
      .applications()
      .then((list) => {
        // Deskody itself never becomes a music context.
        if (!stale)
          setApps(list.filter((a) => a.id !== "dev.musicoptimizer.desktop"));
      })
      .catch((e) => {
        if (!stale) setError(String(e instanceof Error ? e.message : e));
      });
    return () => {
      stale = true;
    };
  }, [revision]);
  const needle = query.trim().toLocaleLowerCase(language);
  const visible = useMemo(
    () =>
      !apps
        ? []
        : needle
          ? apps
              .filter((a) =>
                a.name.toLocaleLowerCase(language).includes(needle),
              )
              .slice(0, 8)
          : popularApplications(apps),
    [apps, needle, language],
  );
  if (error)
    return (
      <p className="onboarding-error" role="alert">
        <CircleAlert size={16} aria-hidden="true" />
        {t(error)}{" "}
        <button type="button" onClick={() => setRevision((n) => n + 1)}>
          {t("Tekrar dene")}
        </button>
      </p>
    );
  return (
    <>
      <div className="application-search">
        <Search size={17} aria-hidden="true" />
        <input
          aria-label={t("Uygulamalarda ara")}
          placeholder={t("Uygulama ara…")}
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          onKeyDown={(e) => {
            if (e.nativeEvent.isComposing) return;
            if (e.key === "Enter" && needle && visible[0]) onChoose(visible[0]);
          }}
        />
        {query && (
          <button
            type="button"
            className="icon-button"
            aria-label={t("Aramayı temizle")}
            onClick={() => setQuery("")}
          >
            <X size={15} />
          </button>
        )}
      </div>
      {!apps ? (
        <p className="onboarding-note" role="status">
          {t("Uygulamalar bulunuyor…")}
        </p>
      ) : visible.length ? (
        <div className="onboarding-apps">
          {visible.map((app) => (
            <button
              type="button"
              key={app.id}
              title={
                visible.some((a) => a !== app && sameApplication(a, app))
                  ? app.id
                  : undefined
              }
              onClick={() => onChoose(app)}
            >
              {app.name}
            </button>
          ))}
        </div>
      ) : (
        <p className="onboarding-note" role="status">
          {t("Aramana uygun uygulama bulunamadı.")}
        </p>
      )}
    </>
  );
}
