import {
  useEffect,
  useRef,
  useState,
  type ReactNode,
  type RefObject,
} from "react";
import {
  AudioLines,
  Check,
  CircleAlert,
  FileText,
  Globe2,
  LoaderCircle,
} from "lucide-react";
import type { StageProps } from "./OnboardingStage";
import { api, desktop } from "./bridge";
import { t } from "./i18n";
import {
  notchBrowsers,
  type Grant,
  type Settings,
  type Snapshot,
} from "./types";

type Kind = "accessibility" | "browser" | "audio";
type State = Grant["state"];

/** State of the optional permissions, kept while the person moves between steps. */
export function usePermissions(
  snapshot: Snapshot,
  onSettings: (settings: Settings) => void,
) {
  const { permissions, settings } = snapshot;
  const [skipped, setSkipped] = useState<Kind[]>([]);
  const [asked, setAsked] = useState<Kind[]>([]);
  const [picked, setPicked] = useState<Kind | null>(null);
  const [error, setError] = useState("");
  const enabling = useRef(false);

  const grant = (kind: Grant["kind"]) =>
    permissions.grants?.find((g) => g.kind === kind);
  const browser = grant("browser");
  const audio = grant("audio");
  const states = new Map<Kind, State>([
    ["accessibility", permissions.accessibility ? "granted" : "undetermined"],
  ]);
  if (browser) states.set("browser", browser.state);
  // Consent alone does not move the bars; their setting has to be on as well.
  if (audio)
    states.set(
      "audio",
      audio.state === "granted" && !settings.notchLiveAudio
        ? "undetermined"
        : audio.state,
    );
  const kinds = [...states.keys()];
  const open = kinds.find(
    (kind) => states.get(kind) !== "granted" && !skipped.includes(kind),
  );
  const current = picked ?? open ?? kinds[kinds.length - 1];
  const currentState = states.get(current) ?? "undetermined";

  const attempt = async (work: () => Promise<unknown>) => {
    setError("");
    try {
      await work();
    } catch (e) {
      setError(String(e instanceof Error ? e.message : e));
    }
  };

  // Turn the bars on once macOS has granted what the person asked for here.
  const enableBars =
    asked.includes("audio") &&
    audio?.state === "granted" &&
    !settings.notchLiveAudio;
  useEffect(() => {
    if (!enableBars || enabling.current) return;
    enabling.current = true;
    void attempt(async () =>
      onSettings(
        await api.quickChange({ kind: "notchLiveAudio", enabled: true }),
      ),
    ).finally(() => {
      enabling.current = false;
      setAsked((kinds) => kinds.filter((kind) => kind !== "audio"));
    });
  }, [enableBars, onSettings]);

  // Move on as soon as the permission on screen is granted.
  const previous = useRef({ current, currentState });
  useEffect(() => {
    const before = previous.current;
    previous.current = { current, currentState };
    if (
      before.current === current &&
      before.currentState !== "granted" &&
      currentState === "granted"
    )
      setPicked(null);
  }, [current, currentState]);

  const stage: StageProps =
    current === "accessibility"
      ? {
          apps: [t("Önizleme")],
          active: 0,
          scene: "write",
          song: { title: t("Yağmurlu piyano"), artist: t("Yavaş ve hafif") },
          playing: true,
          reads: { part: "title", text: t("Ders notları.pdf") },
        }
      : current === "browser"
        ? {
            apps: [browser?.name ?? ""],
            active: 0,
            scene: "browser",
            song: { title: t("Derin odak"), artist: t("Sözsüz, sakin") },
            playing: true,
            reads: { part: "address", text: "github.com" },
          }
        : {
            apps: [
              settings.provider === "spotify" ? "Spotify" : "YouTube Music",
            ],
            active: 0,
            scene: "player",
            song: { title: t("Gün ışığı"), artist: t("Enerjik ritimler") },
            playing: true,
            reads: { part: "sound" },
          };

  return {
    stage,
    kinds,
    states,
    skipped,
    current,
    error,
    done: !open,
    asking: asked.includes(current),
    browserName: browser?.name ?? "",
    needsBrowserChoice: settings.provider === "system",
    notchBrowser: settings.notchBrowser,
    pick: (kind: Kind) => {
      setError("");
      setPicked(kind);
    },
    skip: () => {
      setError("");
      setSkipped((all) => [...all.filter((k) => k !== current), current]);
      setPicked(null);
    },
    allow: () => {
      setAsked((all) => [...all.filter((k) => k !== current), current]);
      setSkipped((all) => all.filter((k) => k !== current));
      setPicked(current);
      void attempt(() => api.permission(current));
    },
    openSettings: () =>
      void attempt(() =>
        api.permission(
          current === "audio"
            ? "settingsAudio"
            : current === "browser"
              ? "settingsAutomation"
              : "settings",
        ),
      ),
    chooseBrowser: (value: Settings["notchBrowser"]) =>
      void attempt(async () =>
        onSettings(
          await api.quickChange({ kind: "notchBrowser", browser: value }),
        ),
      ),
  };
}

/** One optional permission at a time: what it adds, and what stays private. */
export function Permissions({
  model,
  heading,
}: {
  model: ReturnType<typeof usePermissions>;
  heading: RefObject<HTMLHeadingElement | null>;
}) {
  const { current, states } = model;
  const text: Record<
    Kind,
    { row: string; icon: ReactNode; title: string; body: string; limit: string }
  > = {
    accessibility: {
      row: t("Pencere ve dosya adı"),
      icon: <FileText size={17} aria-hidden="true" />,
      title: t("PDF açınca müziğin değişsin."),
      body: t(
        "Erişilebilirlik izniyle Deskody öndeki pencerenin ve dosyanın adını okur. Kurallarını belgeye göre de kurabilirsin.",
      ),
      limit: t("Yazdıklarını okumaz, ekranını kaydetmez."),
    },
    browser: {
      row: t("Tarayıcı sekmesi"),
      icon: <Globe2 size={17} aria-hidden="true" />,
      title: t("Her siteye ayrı müzik ver."),
      body: t(
        "Deskody, {} içindeki açık sekmenin adresini okur. Örneğin github.com için bir şarkı seçebilirsin.",
        model.browserName,
      ),
      limit: t("Sayfanın içeriğini okumaz. Adres bilgisayarından çıkmaz."),
    },
    audio: {
      row: t("Canlı çubuklar"),
      icon: <AudioLines size={17} aria-hidden="true" />,
      title: t("Çubuklar müziğinle oynasın."),
      body: t(
        "Sistem sesi izniyle Deskody müziğinin sesini ölçer. Çentikteki çubuklar baslarla ve tizlerle hareket eder.",
      ),
      limit: t("Ses kaydedilmez, mikrofon kullanılmaz."),
    },
  };
  const state = states.get(current);
  return (
    <>
      <h1 ref={heading} tabIndex={-1}>
        {text[current].title}
      </h1>
      <p>{text[current].body}</p>
      <p className="onboarding-limit">{text[current].limit}</p>
      <Access
        state={state ?? "undetermined"}
        asking={model.asking}
        waiting={
          current === "accessibility"
            ? t("Açılan listede Deskody’yi aç, sonra buraya dön.")
            : t("macOS sorunca İzin Ver’i seç.")
        }
        error={model.error}
        onAllow={model.allow}
        onSkip={model.skip}
        onSettings={model.openSettings}
      >
        {current === "audio" && model.needsBrowserChoice && (
          <label className="field">
            {t("YouTube Music tarayıcısı")}
            <select
              value={model.notchBrowser ?? ""}
              onChange={(e) =>
                model.chooseBrowser(
                  (e.target.value || null) as Settings["notchBrowser"],
                )
              }
            >
              <option value="">{t("Tarayıcı seç")}</option>
              {Object.entries(notchBrowsers).map(([id, name]) => (
                <option key={id} value={id}>
                  {name}
                </option>
              ))}
            </select>
          </label>
        )}
      </Access>
      <ul className="onboarding-permissions" aria-label={t("İzinler")}>
        {model.kinds.map((kind) => {
          const granted = states.get(kind) === "granted";
          return (
            <li key={kind} className={granted ? "granted" : ""}>
              <button
                type="button"
                aria-current={kind === current ? "true" : undefined}
                onClick={() => model.pick(kind)}
              >
                {granted ? (
                  <Check size={17} aria-hidden="true" />
                ) : (
                  text[kind].icon
                )}
                {text[kind].row}
                <small>
                  {granted
                    ? t("Açık")
                    : model.skipped.includes(kind)
                      ? t("Atlandı")
                      : ""}
                </small>
              </button>
            </li>
          );
        })}
      </ul>
    </>
  );
}

/** Spotify cannot be controlled at all without this one, so it is asked with the source. */
export function SpotifyAccess({ grant }: { grant: Grant }) {
  const [asking, setAsking] = useState(false);
  const [error, setError] = useState("");
  const request = async (kind: string) => {
    setError("");
    try {
      await api.permission(kind);
    } catch (e) {
      setError(String(e instanceof Error ? e.message : e));
    }
  };
  if (grant.state === "granted") return null;
  return (
    <Access
      state={grant.state}
      asking={asking}
      intro={t(
        "Şarkını başlatıp duraklatmak için Deskody’nin Spotify’ı kontrol etmesi gerekir. Spotify kapalıysa arka planda açılır.",
      )}
      allowText={t("Spotify’a bağlan")}
      waiting={t("macOS sorunca İzin Ver’i seç.")}
      error={error}
      onAllow={() => {
        setAsking(true);
        void request("spotify");
      }}
      onSettings={() => void request("settingsAutomation")}
    />
  );
}

function Access({
  state,
  asking,
  intro,
  allowText,
  waiting,
  error,
  onAllow,
  onSkip,
  onSettings,
  children,
}: {
  state: State;
  asking: boolean;
  intro?: string;
  allowText?: string;
  waiting: string;
  error: string;
  onAllow: () => void;
  onSkip?: () => void;
  onSettings: () => void;
  children?: ReactNode;
}) {
  const denied = state === "denied";
  return (
    <div className="onboarding-access">
      {state === "granted" ? (
        <ul className="onboarding-checks">
          <li className="done">
            <Check size={17} aria-hidden="true" />
            {t("İzin verildi")}
          </li>
        </ul>
      ) : (
        <>
          {intro && !denied && <p>{intro}</p>}
          {denied && (
            <p>
              {t("Bu izin kapalı. Sistem Ayarları’nda Deskody’yi açabilirsin.")}
            </p>
          )}
          <div className="onboarding-access-actions">
            <button
              type="button"
              className="onboarding-allow"
              disabled={!desktop}
              onClick={denied ? onSettings : onAllow}
            >
              {denied
                ? t("Sistem Ayarları’nı aç")
                : asking
                  ? t("Yeniden sor")
                  : (allowText ?? t("İzin ver"))}
            </button>
            {onSkip && (
              <button
                type="button"
                className="onboarding-quiet"
                onClick={onSkip}
              >
                {t("Bunu atla")}
              </button>
            )}
          </div>
          {asking && !denied && (
            <ul className="onboarding-checks" aria-live="polite">
              <li>
                <LoaderCircle size={17} aria-hidden="true" />
                {waiting}
              </li>
            </ul>
          )}
        </>
      )}
      {children}
      {error && (
        <p className="onboarding-error" role="alert">
          <CircleAlert size={16} aria-hidden="true" /> {t(error)}
        </p>
      )}
    </div>
  );
}
