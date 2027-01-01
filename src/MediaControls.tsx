import { useState } from "react";
import { Music2, Pause, Play, SkipBack, SkipForward } from "lucide-react";
import { desktop } from "./bridge";
import { t } from "./i18n";
import type { Player, TransportRequest } from "./types";
import { mediaDuration, mediaTime, usePlayback } from "./usePlayback";
import "./media.css";

export default function MediaControls({
  player,
  compact = false,
  mediaInterrupted = false,
  disabled,
  onMedia,
  onTransport,
}: {
  player: Player | null | undefined;
  compact?: boolean;
  mediaInterrupted?: boolean;
  disabled: boolean;
  onMedia: (action: "play" | "pause") => void;
  onTransport: (request: TransportRequest) => void;
}) {
  const [failedImage, setFailedImage] = useState("");
  const playback = usePlayback(player, disabled, onTransport);
  const image = player?.artwork;
  const showImage =
    image &&
    image !== failedImage &&
    /^data:image\/(png|jpeg|webp);base64,/.test(image);
  const playing = player?.playing === true;
  const playLabel = t(
    playing
      ? "Müziği duraklat"
      : mediaInterrupted
        ? "Bu sefer devam et"
        : "Müziği çal",
  );
  const skip = (kind: "next" | "previous") => {
    if (player) onTransport({ playerId: player.id, action: { kind } });
  };
  return (
    <div className={`media-player ${compact ? "media-compact" : "media-full"}`}>
      <div className="media-summary">
        <div className="media-cover">
          {showImage ? (
            <img
              src={image}
              alt={t("Albüm kapağı")}
              onError={() => setFailedImage(image)}
            />
          ) : (
            <Music2 aria-hidden="true" />
          )}
        </div>
        <div className="media-details">
          <h3 title={player?.track}>
            {player?.track || t("Oynatıcı bekleniyor")}
          </h3>
          <p title={player?.artist}>
            {player?.artist ||
              (player
                ? t("Parça bilgisi yok")
                : t("Spotify veya YouTube Music’i aç"))}
          </p>
          {player && <span className="media-source">{t(player.name)}</span>}
        </div>
      </div>
      <div className="media-timeline">
        <input
          {...playback.input}
          title={
            playback.canSeek
              ? t("Oynatma konumu")
              : t("Bu parçada konum değiştirme desteklenmiyor")
          }
          onPointerDown={playback.begin}
          onPointerUp={playback.commit}
          onPointerCancel={playback.cancel}
        />
        <div className="media-times" aria-hidden="true">
          <span>{mediaTime(playback.position)}</span>
          <span>{mediaDuration(playback.displayDuration)}</span>
        </div>
      </div>
      <div className="media-buttons">
        <button
          type="button"
          aria-label={t("Önceki parça")}
          title={t("Önceki parça")}
          disabled={disabled || !desktop || !player?.canPrevious}
          onClick={() => skip("previous")}
        >
          <SkipBack size={20} fill="currentColor" />
        </button>
        <button
          type="button"
          className="media-toggle"
          aria-label={playLabel}
          title={playLabel}
          disabled={
            disabled ||
            !desktop ||
            !(playing ? player?.canPause : player?.canPlay)
          }
          onClick={() => onMedia(playing ? "pause" : "play")}
        >
          {playing ? (
            <Pause size={22} fill="currentColor" />
          ) : (
            <Play size={22} fill="currentColor" />
          )}
        </button>
        <button
          type="button"
          aria-label={t("Sonraki parça")}
          title={t("Sonraki parça")}
          disabled={disabled || !desktop || !player?.canNext}
          onClick={() => skip("next")}
        >
          <SkipForward size={20} fill="currentColor" />
        </button>
      </div>
    </div>
  );
}
