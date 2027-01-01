import { useEffect, useRef, useState, type ReactNode } from "react";
import {
  Check,
  Heart,
  ListPlus,
  Pause,
  Play,
  Plus,
  Repeat,
  Repeat1,
  RotateCcw,
  RotateCw,
  Shuffle,
  SkipBack,
  SkipForward,
} from "lucide-react";
import { api } from "./bridge";
import { t } from "./i18n";
import type { Player, Playlist, TransportAction } from "./types";

/** The buttons of the notch in one row. Those the player cannot answer are left out. */
export function Transport({
  player,
  disabled,
  interrupted,
  canSkip,
  onSkip,
  onMedia,
  onAction,
  onLike,
  onSave,
}: {
  player: Player;
  disabled: boolean;
  /** Something else makes sound, so playing is an exception for this time. */
  interrupted: boolean;
  canSkip: boolean;
  onSkip: (seconds: number) => void;
  onMedia: (action: "play" | "pause") => void;
  onAction: (action: TransportAction) => void;
  onLike: (liked: boolean) => void;
  onSave: (playlist: Playlist) => void;
}) {
  const playing = player.playing === true;
  const { liked, shuffle, repeat } = player;
  const nextRepeat =
    repeat === "off"
      ? "all"
      : repeat === "all" && player.canRepeatOne
        ? "one"
        : "off";
  const button = (
    label: string,
    icon: ReactNode,
    onClick: () => void,
    {
      className = "",
      enabled = true,
      pressed = undefined as boolean | undefined,
    } = {},
  ) => (
    <button
      className={className}
      aria-label={t(label)}
      title={t(label)}
      aria-pressed={pressed}
      disabled={disabled || !enabled}
      onClick={onClick}
    >
      {icon}
    </button>
  );
  // A missing button keeps its place while its counterpart is there, so play stays centred.
  const pair = (left: ReactNode, right: ReactNode) =>
    left || right ? [left || <span />, right || <span />] : [null, null];

  const [like, save] = pair(
    typeof liked === "boolean" &&
      button(
        liked ? "Beğeniyi geri al" : "Şarkıyı beğen",
        <Heart size={20} fill={liked ? "currentColor" : "none"} />,
        () => onLike(!liked),
        { className: liked ? "minor liked" : "minor" },
      ),
    player.canSave && (
      <SaveButton
        key={player.trackId}
        player={player}
        disabled={disabled}
        onSave={onSave}
      />
    ),
  );
  const [mix, again] = pair(
    typeof shuffle === "boolean" &&
      button(
        shuffle ? "Karıştırmayı kapat" : "Karıştırmayı aç",
        <Shuffle size={19} />,
        () => onAction({ kind: "shuffle", on: !shuffle }),
        { className: shuffle ? "minor on" : "minor" },
      ),
    repeat &&
      button(
        nextRepeat === "all"
          ? "Listeyi tekrarla"
          : nextRepeat === "one"
            ? "Bu şarkıyı tekrarla"
            : "Tekrarı kapat",
        repeat === "one" ? <Repeat1 size={19} /> : <Repeat size={19} />,
        () => onAction({ kind: "repeat", mode: nextRepeat }),
        { className: repeat === "off" ? "minor" : "minor on" },
      ),
  );
  return (
    <div className="transport">
      {like}
      {mix}
      {button("10 saniye geri", <TenSeconds back />, () => onSkip(-10), {
        enabled: canSkip,
      })}
      {button(
        "Önceki parça",
        <SkipBack size={25} fill="currentColor" />,
        () => onAction({ kind: "previous" }),
        { enabled: !!player.canPrevious },
      )}
      {button(
        playing
          ? "Müziği duraklat"
          : interrupted
            ? "Bu sefer devam et"
            : "Müziği çal",
        playing ? (
          <Pause size={25} fill="currentColor" strokeWidth={0} />
        ) : (
          <Play size={25} fill="currentColor" strokeWidth={0} />
        ),
        () => onMedia(playing ? "pause" : "play"),
        {
          className: "transport-main",
          enabled: playing ? player.canPause : player.canPlay,
        },
      )}
      {button(
        "Sonraki parça",
        <SkipForward size={25} fill="currentColor" />,
        () => onAction({ kind: "next" }),
        { enabled: !!player.canNext },
      )}
      {button("10 saniye ileri", <TenSeconds />, () => onSkip(10), {
        enabled: canSkip,
      })}
      {again}
      {save}
    </div>
  );
}

const TenSeconds = ({ back = false }) => {
  const Arrow = back ? RotateCcw : RotateCw;
  return (
    <span className="ten">
      <Arrow size={27} strokeWidth={1.6} />
      <b aria-hidden="true">10</b>
    </span>
  );
};

/** Adds the song to one of the user's playlists, which are read when the list opens. */
function SaveButton({
  player,
  disabled,
  onSave,
}: {
  player: Player;
  disabled: boolean;
  onSave: (playlist: Playlist) => void;
}) {
  const [open, setOpen] = useState(false);
  const [lists, setLists] = useState<Playlist[] | null>(null);
  const [error, setError] = useState("");
  const root = useRef<HTMLSpanElement>(null);
  const opener = useRef<HTMLButtonElement>(null);
  const { id, trackId = "" } = player;
  useEffect(() => {
    if (!open) return;
    let current = true;
    setLists(null);
    setError("");
    api.playlists(id, trackId).then(
      (found) => current && setLists(found),
      (reason) => current && setError(String(reason)),
    );
    const outside = (e: Event) => {
      if (!root.current?.contains(e.target as Node)) setOpen(false);
    };
    const key = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      setOpen(false);
      opener.current?.focus();
    };
    document.addEventListener("pointerdown", outside);
    document.addEventListener("keydown", key);
    return () => {
      current = false;
      document.removeEventListener("pointerdown", outside);
      document.removeEventListener("keydown", key);
    };
  }, [open, id, trackId]);
  return (
    <span className="save" ref={root}>
      <button
        ref={opener}
        className={open ? "minor on" : "minor"}
        aria-label={t("Listeye kaydet")}
        title={t("Listeye kaydet")}
        aria-expanded={open}
        disabled={disabled}
        onClick={() => setOpen(!open)}
      >
        <ListPlus size={21} />
      </button>
      {open && (
        <div
          className="save-lists"
          role="group"
          aria-label={t("Listeye kaydet")}
        >
          {lists?.length ? (
            lists.map((list) => (
              <button
                key={list.id}
                disabled={disabled || list.saved}
                title={list.saved ? t("Şarkı bu listede") : undefined}
                onClick={() => {
                  setOpen(false);
                  opener.current?.focus();
                  onSave(list);
                }}
              >
                <span>{list.title}</span>
                {list.saved ? <Check size={16} /> : <Plus size={16} />}
              </button>
            ))
          ) : (
            <p role={error ? "alert" : "status"}>
              {error
                ? t(error)
                : lists
                  ? t(
                      "{} hesabında şarkı ekleyebileceğin bir liste yok.",
                      player.name,
                    )
                  : t("Yükleniyor…")}
            </p>
          )}
        </div>
      )}
    </span>
  );
}
