import {
  useEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type KeyboardEvent,
  type PointerEvent,
  type ReactNode,
  type WheelEvent,
} from "react";
import { desktop } from "./bridge";
import {
  angleOf,
  between,
  byOrder,
  FIXED,
  follow,
  onCircle,
  RING,
  ringValue,
  stations,
  TICK,
} from "./dialMath";
import { t } from "./i18n";
import { AppMark, Cover, ruleCover, type Pictures } from "./RuleArt";
import { ruleMusic, ruleSentence, ruleSubject } from "./ruleText";
import { targetsSpotify } from "./settings";
import { Transport } from "./Transport";
import type {
  Player,
  Playlist,
  Rule,
  Snapshot,
  TransportRequest,
} from "./types";
import { mediaDuration, mediaTime, usePlayback } from "./usePlayback";

const [CX, CY] = [340, 338];
const arc = (() => {
  const [x, y] = onCircle(141, -RING);
  const [u, v] = onCircle(141, RING);
  return `M${x} ${y}A141 141 0 1 1 ${u} ${v}`;
})();
// Where the pointer takes hold of the ring: a wide band outside the cover.
const grip = (() => {
  const [x, y] = onCircle(151, -RING - 7);
  const [u, v] = onCircle(151, RING + 7);
  return `M${x} ${y}A151 151 0 1 1 ${u} ${v}`;
})();
const line = (from: number, to: number, angle: number) => {
  const [x, y] = onCircle(from, angle);
  const [u, v] = onCircle(to, angle);
  return `M${x.toFixed(2)} ${y.toFixed(2)}L${u.toFixed(2)} ${v.toFixed(2)}`;
};
const scale = Array.from({ length: 117 }, (_, i) =>
  line(226, 235, (i - 58) * TICK),
).join("");
// The ticks beside the needle stand up like the bars of the logo.
const raised = [17, 15, 26, 20, 43, 20, 26, 15, 17]
  .map((height, i) => line(226, 226 + height, (i - 4) * TICK))
  .join("");

/** The page "Now": what plays, for which application, and every other rule around it. */
export function Dial({
  snapshot,
  rules: all,
  icons,
  covers,
  busy,
  onMedia,
  onTransport,
  onLike,
  onSave,
  onEdit,
  onAdd,
  onOpenSource,
  onSettings,
}: {
  snapshot: Snapshot;
  rules: Rule[];
  icons: Pictures;
  covers: Pictures;
  busy: boolean;
  onMedia: (action: "play" | "pause" | "resumeAutomation") => void;
  onTransport: (request: TransportRequest) => void | Promise<boolean>;
  onLike: (player: Player, liked: boolean) => void;
  onSave: (player: Player, playlist: Playlist) => void;
  onEdit: (rule: Rule) => void;
  /** A new rule, for the application in use when there is one. */
  onAdd: (forThisApplication: boolean) => void;
  onOpenSource: () => void;
  onSettings: () => void;
}) {
  const { status, settings } = snapshot;
  const { player } = status;
  const disabled = busy || !desktop;
  const rules = useMemo(
    () => all.filter((rule) => rule.enabled).sort(byOrder),
    [all],
  );
  const active = status.enabled
    ? rules.findIndex((rule) => rule.id === status.activeRule)
    : -1;
  // Without a rule in force the needle stays, dimmed, where it was.
  const last = useRef(0);
  if (active >= 0) last.current = active;
  const [turned, setTurned] = useState<number | null>(null);
  const [peek, setPeek] = useState<string | null>(null);
  const wheel = useRef(0);
  const group = useRef<HTMLDivElement>(null);
  useEffect(() => {
    setTurned(null);
    setPeek(null);
  }, [status.activeRule]);

  const turning = rules.length > FIXED;
  const rest = Math.min(last.current, Math.max(0, rules.length - 1));
  const focus = turned === null ? rest : Math.min(turned, rules.length - 1);
  const shown = stations(rules.length, focus);
  const needle = shown.find((station) => station.index === rest)?.angle;
  const looked = rules.find((rule) => rule.id === peek);

  const turn = (by: number) =>
    setTurned((((focus + by) % rules.length) + rules.length) % rules.length);
  const onWheel = (e: WheelEvent) => {
    if (!turning) return;
    wheel.current +=
      Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
    const steps = Math.trunc(wheel.current / 50);
    if (!steps) return;
    wheel.current -= steps * 50;
    turn(Math.sign(steps));
  };
  const onKeyDown = (e: KeyboardEvent) => {
    const by = e.key === "ArrowRight" ? 1 : e.key === "ArrowLeft" ? -1 : 0;
    const from = Number(
      (e.target as HTMLElement).closest<HTMLElement>("[data-station]")?.dataset
        .station ?? NaN,
    );
    if (!by || Number.isNaN(from)) return;
    e.preventDefault();
    const next = (from + by + rules.length) % rules.length;
    if (turning) setTurned(next);
    requestAnimationFrame(() =>
      group.current
        ?.querySelector<HTMLElement>(`[data-station="${next}"]`)
        ?.focus(),
    );
  };

  const playback = usePlayback(player, disabled, onTransport);
  const ring = useRef<SVGSVGElement>(null);
  // The pointer's angle during a drag, and how far beside the knob it took hold.
  const drag = useRef<{ angle: number; beside: number } | null>(null);
  const [held, setHeld] = useState(false);
  const [hover, setHover] = useState<number | null>(null);
  const along = playback.timeline ? playback.value / playback.max : 0;
  const knobAngle = (along * 2 - 1) * RING;
  const knob = onCircle(141, knobAngle);
  /** Null close to the centre, where a small movement would turn the ring far. */
  const pointerAngle = (e: PointerEvent) => {
    const box = ring.current!.getBoundingClientRect();
    const unit = box.width / 680;
    const x = (e.clientX - box.left) / unit - CX;
    const y = (e.clientY - box.top) / unit - CY;
    return Math.hypot(x, y) < 40 ? null : angleOf(x, y);
  };
  const seekTo = (angle: number) =>
    playback.seek(playback.max * ringValue(angle));
  const onRingDown = (e: PointerEvent) => {
    const angle = pointerAngle(e);
    if (!playback.canSeek || e.button || angle === null) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    const beside = between(angle, knobAngle);
    setHeld(true);
    setHover(null);
    // The knob itself is picked up where it is; anywhere else it comes to the pointer.
    if (Math.abs(beside) < 6) drag.current = { angle, beside };
    else {
      drag.current = { angle, beside: 0 };
      seekTo(angle);
    }
  };
  const onRingMove = (e: PointerEvent) => {
    const angle = pointerAngle(e);
    if (angle === null) return;
    if (!drag.current) {
      if (playback.canSeek && e.pointerType === "mouse")
        setHover(ringValue(angle));
      return;
    }
    drag.current.angle = follow(drag.current.angle, angle);
    if (playback.canSeek) seekTo(drag.current.angle + drag.current.beside);
  };
  const endDrag = (finish: () => void) => {
    if (!drag.current) return;
    drag.current = null;
    setHeld(false);
    finish();
  };
  const marked = held ? along : hover;
  const mark = marked === null ? null : onCircle(141, (marked * 2 - 1) * RING);
  const label = marked === null ? null : onCircle(181, (marked * 2 - 1) * RING);

  const source = targetsSpotify(settings)
    ? "Spotify"
    : settings.targetPlayer === "browser:music.youtube.com"
      ? "YouTube Music"
      : null;
  const unpaired = source === "YouTube Music" && !status.bridgeConnected;
  const playing = player?.playing === true;
  const rule = active >= 0 ? rules[active] : null;
  const app = status.lastContext?.app;

  let why: ReactNode = null;
  if (!desktop) why = null;
  else if (!status.enabled)
    why = t("Otomasyon kapalı. Uygulama değiştirince müzik değişmez.");
  else if (status.manualOverride)
    why = (
      <>
        {t("Müziği sen duraklattın.")}
        <button
          className="text-button"
          disabled={busy}
          onClick={() => onMedia("resumeAutomation")}
        >
          {t("Otomasyona dön")}
        </button>
      </>
    );
  else if (status.mediaInterrupted)
    why = (
      <>
        {t(status.decision)}
        {player?.canPause && (
          <button
            className="text-button"
            disabled={busy}
            onClick={() => onMedia("pause")}
          >
            {t("Sessiz kal")}
          </button>
        )}
      </>
    );
  else if (rule)
    why =
      rule.action.kind === "pause"
        ? t("{} açıkken müzik durur", ruleSubject(rule.matcher))
        : playing
          ? t("{} açık olduğu için çalıyor", ruleSubject(rule.matcher))
          : t("{} açık", ruleSubject(rule.matcher));
  else if (app)
    why = (
      <>
        {t("{} için kural yok", app)}
        <button className="text-button" onClick={() => onAdd(true)}>
          {t("Kural ekle")}
        </button>
      </>
    );

  const first = !all.length && !player;
  const music = looked && ruleMusic(looked);
  return (
    <section className="dial-page" aria-label={t("Şimdi")}>
      <h1 className="unseen">{t("Şimdi")}</h1>
      <div
        className={`dial ${rule && !looked ? "" : "dial-resting"} ${held ? "dial-held" : ""}`}
        onWheel={onWheel}
      >
        <svg
          ref={ring}
          viewBox={`${-CX} ${-CY} 680 490`}
          fill="none"
          strokeLinecap="round"
          aria-hidden="true"
        >
          <path className="dial-scale" d={scale} />
          {needle !== undefined && (
            <g
              className="dial-needle"
              style={{ transform: `rotate(${needle}deg)` }}
            >
              <path d={raised} />
              <path d="M0 -160V-217" />
            </g>
          )}
          <path className="ring" d={arc} />
          {playback.timeline && (
            <>
              <path
                className="ring-done"
                d={arc}
                pathLength={1}
                strokeDasharray={`${along} 2`}
              />
              {mark && !held && (
                <circle className="ring-mark" cx={mark[0]} cy={mark[1]} r="4" />
              )}
              {playback.canSeek && (
                <circle className="ring-knob" cx={knob[0]} cy={knob[1]} r="9" />
              )}
              <path
                className={`ring-grip ${playback.canSeek ? "" : "ring-fixed"}`}
                d={grip}
                onPointerDown={onRingDown}
                onPointerMove={onRingMove}
                onPointerLeave={() => setHover(null)}
                onPointerUp={() => endDrag(playback.commit)}
                onPointerCancel={() => endDrag(playback.cancel)}
              />
            </>
          )}
        </svg>
        <input
          {...playback.input}
          className="ring-input unseen"
          title={t("Oynatma konumu")}
        />
        <div className="disc">
          <Cover
            rule={looked}
            image={
              looked
                ? ruleCover(looked, covers)
                : player?.artwork ||
                  (rule && status.keep?.kept ? ruleCover(rule, covers) : null)
            }
          />
        </div>
        {label && playback.canSeek && (
          <output
            className="ring-label"
            aria-hidden="true"
            style={{ "--x": label[0], "--y": label[1] } as CSSProperties}
          >
            {mediaTime(marked! * playback.max)}
          </output>
        )}
        {playback.timeline && !looked && (
          <div className="ring-times" aria-hidden="true">
            <span>{mediaTime(playback.position)}</span>
            <span>{mediaDuration(playback.displayDuration)}</span>
          </div>
        )}
        <div
          ref={group}
          role="group"
          aria-label={t("Kurallar")}
          onKeyDown={onKeyDown}
        >
          {shown.map(({ index, angle, away }) => {
            const station = rules[index];
            return (
              <button
                key={station.id}
                data-station={index}
                className="station"
                style={
                  { "--a": `${angle}deg`, "--away": away } as CSSProperties
                }
                aria-label={ruleSentence(station)}
                title={ruleSentence(station)}
                aria-current={index === active || undefined}
                aria-pressed={station.id === peek}
                onClick={() => setPeek(station.id === peek ? null : station.id)}
              >
                <AppMark rule={station} icons={icons} />
              </button>
            );
          })}
        </div>
      </div>

      {looked && music ? (
        <div className="now-words" key="station">
          <h2 className={music.title.length > 32 ? "long" : undefined}>
            {music.title || ruleSubject(looked.matcher)}
          </h2>
          <p>
            {music.title
              ? music.artist || looked.name
              : looked.action.kind === "pause"
                ? t("Müzik durur")
                : t("Müzik devam eder")}
          </p>
          <div className="now-actions">
            <button className="button primary" onClick={() => onEdit(looked)}>
              {t("Düzenle")}
            </button>
            <button className="button secondary" onClick={() => setPeek(null)}>
              {t("Geri dön")}
            </button>
          </div>
          <div className="why">
            {t(
              looked.action.kind === "pause"
                ? "{} açıkken müzik durur"
                : "{} açılınca çalar",
              ruleSubject(looked.matcher),
            )}
          </div>
        </div>
      ) : first ? (
        <div className="now-words" key="first">
          <h2>{t("İlk kuralını ekle")}</h2>
          <p>{t("Bir uygulama ve ona bir müzik seç")}</p>
          <div className="now-actions">
            <button className="button primary" onClick={() => onAdd(false)}>
              {t("Kural ekle")}
            </button>
          </div>
          <div className="why" />
        </div>
      ) : !player ? (
        <div className="now-words" key="quiet">
          <h2>{t("Müzik kapalı")}</h2>
          <p>
            {!source
              ? t("Ayarlar’dan bir müzik kaynağı seç")
              : unpaired
                ? t("Tarayıcıdaki eklenti henüz bağlı değil")
                : t("{} açılınca burada görünür", source)}
          </p>
          <div className="now-actions">
            {source && !unpaired && (
              <button
                className="button secondary"
                disabled={disabled}
                onClick={onOpenSource}
              >
                {t(
                  source === "Spotify" ? "Spotify’ı aç" : "YouTube Music’i aç",
                )}
              </button>
            )}
            <button className="button secondary" onClick={onSettings}>
              {t(unpaired ? "Tarayıcıya bağlan" : "Müzik kaynağı")}
            </button>
          </div>
          <div className="why" role="status">
            {why}
          </div>
        </div>
      ) : (
        <div className="now-words" key="music">
          <h2
            title={player.track}
            className={player.track.length > 32 ? "long" : undefined}
          >
            {player.track || t("Parça bilgisi yok")}
          </h2>
          <p title={player.artist}>{player.artist}</p>
          <Transport
            player={player}
            disabled={disabled}
            interrupted={status.mediaInterrupted === true}
            canSkip={playback.canSeek}
            onSkip={playback.skip}
            onMedia={onMedia}
            onAction={(action) =>
              void onTransport({ playerId: player.id, action })
            }
            onLike={(liked) => onLike(player, liked)}
            onSave={(playlist) => onSave(player, playlist)}
          />
          <div className="why" role="status">
            {why}
          </div>
        </div>
      )}
    </section>
  );
}
