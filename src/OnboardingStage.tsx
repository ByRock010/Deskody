import { AudioLines, Music2 } from "lucide-react";
import { t } from "./i18n";

export interface StageSong {
  title: string;
  artist: string;
  artwork?: string | null;
}
export type Scene =
  "code" | "write" | "design" | "player" | "browser" | "empty";

export interface StageProps {
  apps: string[];
  active: number;
  /** Dock item the person should switch to. */
  waiting?: number;
  scene: Scene;
  song: StageSong | null;
  playing: boolean;
  /** Mark where Deskody lives once the window is closed. */
  point?: boolean;
  /** What Deskody reads: the window title, the tab address or the sound itself. */
  reads?: { part: "title" | "address"; text: string } | { part: "sound" };
  onPick?: (index: number) => void;
}

/** A small desktop that shows what Deskody does: application below, music in the notch. */
export function OnboardingStage({
  apps,
  active,
  waiting,
  scene,
  song,
  playing,
  point,
  reads,
  onPick,
}: StageProps) {
  return (
    <div
      className={`stage stage-${scene} ${point ? "stage-point" : ""} ${reads ? `stage-reads-${reads.part}` : ""}`}
      role="group"
      aria-label={t("Örnek masaüstü")}
    >
      <div className="stage-menubar" aria-hidden="true">
        <span>{apps[active]}</span>
        <span className="stage-status">
          <AudioLines size={13} />
        </span>
      </div>
      <div
        className={`stage-notch ${song ? "open" : ""}`}
        role="status"
        aria-label={song ? t("Çalan: {}", song.title) : t("Müzik yok")}
      >
        {song && (
          <div className="stage-song" key={song.title} aria-hidden="true">
            <span className="stage-cover">
              <Music2 size={17} />
              {song.artwork && (
                <img
                  src={song.artwork}
                  alt=""
                  draggable={false}
                  onError={(e) => {
                    e.currentTarget.hidden = true;
                  }}
                />
              )}
            </span>
            <span className="stage-title">
              <strong>{song.title}</strong>
              <small>{song.artist}</small>
            </span>
            <span className={`stage-bars ${playing ? "playing" : ""}`}>
              {[0, 1, 2, 3, 4, 5, 6].map((bar) => (
                <i key={bar} />
              ))}
            </span>
          </div>
        )}
      </div>
      <div
        className="stage-window"
        key={`${scene}-${active}`}
        aria-hidden="true"
      >
        <div className="stage-titlebar">
          <i />
          <i />
          <i />
          <span>{reads?.part === "title" ? reads.text : apps[active]}</span>
        </div>
        {reads?.part === "address" && (
          <div className="stage-address">
            <span>{reads.text}</span>
          </div>
        )}
        <div className="stage-canvas">
          {scene === "code" &&
            [38, 62, 54, 71, 30, 58, 44].map((width, i) => (
              <i
                key={i}
                style={{
                  width: `${width}%`,
                  marginLeft: `${[0, 6, 12, 12, 6, 6, 0][i]}%`,
                }}
              />
            ))}
          {scene === "write" &&
            [46, 92, 88, 94, 60, 90, 72].map((width, i) => (
              <i key={i} style={{ width: `${width}%` }} />
            ))}
          {scene === "browser" &&
            [34, 88, 80, 52].map((width, i) => (
              <i key={i} style={{ width: `${width}%` }} />
            ))}
          {scene === "design" && (
            <>
              <b />
              <b />
              <b />
            </>
          )}
          {scene === "player" && <div className="stage-disc" />}
          {scene === "empty" && <AudioLines size={42} />}
        </div>
      </div>
      <div className="stage-dock">
        {apps.map((name, index) => {
          const className = `${index === active ? "active" : ""} ${index === waiting ? "waiting" : ""}`;
          const tile = (
            <>
              <span className="stage-tile" aria-hidden="true">
                {name === "Deskody" ? (
                  <AudioLines size={20} />
                ) : (
                  Array.from(name)[0]?.toLocaleUpperCase()
                )}
              </span>
              <span className="stage-app">{name}</span>
            </>
          );
          return onPick ? (
            <button
              type="button"
              key={index}
              className={className}
              aria-pressed={index === active}
              onClick={() => onPick(index)}
            >
              {tile}
            </button>
          ) : (
            <span key={index} className={className}>
              {tile}
            </span>
          );
        })}
      </div>
    </div>
  );
}
