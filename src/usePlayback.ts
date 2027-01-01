import { useEffect, useRef, useState } from "react";
import type { ChangeEvent, KeyboardEvent } from "react";
import { api, desktop } from "./bridge";
import { t } from "./i18n";
import type { Player, TransportRequest } from "./types";

export function mediaTime(value: number | null | undefined): string {
  if (value == null || !Number.isFinite(value) || value < 0) return "—:—";
  const seconds = Math.floor(value);
  const minutes = Math.floor(seconds / 60);
  return minutes >= 60
    ? `${Math.floor(minutes / 60)}:${String(minutes % 60).padStart(2, "0")}:${String(seconds % 60).padStart(2, "0")}`
    : `${minutes}:${String(seconds % 60).padStart(2, "0")}`;
}
// Match YouTube Music's total-time label without rounding the actual seek range.
export function mediaDuration(value: number | null | undefined): string {
  return mediaTime(value == null || value < 0 ? value : Math.ceil(value));
}
export function playbackPosition(
  player: Player | null | undefined,
  now: number,
): number | null {
  if (player?.position == null || !Number.isFinite(player.position))
    return null;
  const elapsed =
    player.playing && player.sampledAt
      ? Math.max(0, Math.min(15, now / 1000 - player.sampledAt))
      : 0;
  return Math.min(
    player.duration ?? Infinity,
    Math.max(0, player.position + elapsed),
  );
}

const seekKeys = [
  "ArrowLeft",
  "ArrowRight",
  "ArrowUp",
  "ArrowDown",
  "Home",
  "End",
  "PageUp",
  "PageDown",
];

/** Position, seeking and the clock of the player on screen; one per view. */
export function usePlayback(
  player: Player | null | undefined,
  disabled: boolean,
  /** A view that returns the command's outcome keeps the new position until it is known. */
  onTransport: (request: TransportRequest) => void | Promise<boolean>,
) {
  const [now, setNow] = useState(Date.now);
  const [draft, setDraft] = useState<number | null>(null);
  const [pending, setPending] = useState<{
    playerId: string;
    trackId: string;
    position: number;
    duration: number;
    displayDuration?: number;
    sentAt: number;
    /** When the seek was carried out; null while it still runs. */
    answeredAt?: number | null;
  } | null>(null);
  const gesture = useRef<{
    playerId: string;
    trackId: string;
    duration: number;
    displayDuration?: number;
  } | null>(null);
  const valueRef = useRef<number | null>(null);
  useEffect(() => {
    const refresh = () => {
      if (!document.hidden) void api.observeMedia().catch(() => {});
    };
    refresh();
    const lease = setInterval(refresh, 2500);
    window.addEventListener("focus", refresh);
    document.addEventListener("visibilitychange", refresh);
    return () => {
      clearInterval(lease);
      window.removeEventListener("focus", refresh);
      document.removeEventListener("visibilitychange", refresh);
    };
  }, []);
  useEffect(() => {
    setNow(Date.now());
    if (!player?.playing && !pending) return;
    const clock = setInterval(() => {
      if (!document.hidden) setNow(Date.now());
    }, 250);
    return () => clearInterval(clock);
  }, [player?.playing, player?.position, player?.sampledAt, pending]);
  // Keep an in-flight gesture bound to its original track until release.
  useEffect(() => {
    valueRef.current = null;
    setDraft(null);
  }, [player?.id, player?.trackId]);

  useEffect(() => {
    if (!pending) return;
    const same =
      pending.playerId === player?.id && pending.trackId === player.trackId;
    const confirmed =
      player?.sampledAt != null &&
      player.sampledAt >= pending.sentAt / 1000 &&
      player.position != null &&
      Math.abs(player.position - pending.position) < 1.5;
    const late =
      pending.answeredAt === null
        ? now - pending.sentAt > 15000
        : now - (pending.answeredAt ?? pending.sentAt) > 3000;
    if (!same || confirmed || late) setPending(null);
  }, [player, pending, now]);
  const samePending =
    pending?.playerId === player?.id && pending?.trackId === player?.trackId
      ? pending
      : null;
  const duration =
    draft != null
      ? gesture.current?.duration
      : (samePending?.duration ?? player?.duration);
  const displayDuration =
    draft != null
      ? (gesture.current?.displayDuration ?? duration)
      : (samePending?.displayDuration ?? player?.displayDuration ?? duration);
  const position =
    draft ??
    (samePending
      ? Math.min(
          samePending.duration,
          samePending.position +
            (player?.playing
              ? Math.max(0, now - samePending.sentAt) / 1000
              : 0),
        )
      : playbackPosition(player, now));
  const timeline =
    duration != null &&
    Number.isFinite(duration) &&
    duration > 0 &&
    position != null;
  const canSeek = !!(
    timeline &&
    player?.canSeek &&
    player.trackId &&
    !disabled &&
    desktop
  );
  const max = timeline ? Math.max(0, duration - 0.05) : 1;
  const begin = () => {
    if (canSeek && player && !gesture.current)
      gesture.current = {
        playerId: player.id,
        trackId: player.trackId!,
        duration: duration!,
        displayDuration: player.displayDuration ?? undefined,
      };
  };
  const cancel = () => {
    gesture.current = null;
    valueRef.current = null;
    setDraft(null);
  };
  const commit = () => {
    const target = gesture.current;
    const value = valueRef.current;
    cancel();
    if (
      canSeek &&
      target &&
      value != null &&
      target.playerId === player?.id &&
      target.trackId === player.trackId
    ) {
      const position = Math.min(max, Math.max(0, value));
      const answer = onTransport({
        playerId: target.playerId,
        action: { kind: "seek", trackId: target.trackId, position },
      });
      const sent = {
        ...target,
        position,
        sentAt: Date.now(),
        answeredAt: answer ? null : undefined,
      };
      setPending(sent);
      void answer?.then((done) =>
        setPending((current) =>
          current !== sent
            ? current
            : done
              ? { ...sent, answeredAt: Date.now() }
              : null,
        ),
      );
    }
  };
  const seek = (value: number) => {
    begin();
    valueRef.current = value;
    setDraft(value);
  };
  /** Moves by seconds, also while an earlier move still runs. */
  const skip = (by: number) => {
    if (!canSeek || position == null) return;
    begin();
    valueRef.current = Math.min(max, Math.max(0, position + by));
    commit();
  };
  const keyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === "Escape") {
      cancel();
      e.preventDefault();
    } else if (seekKeys.includes(e.key)) begin();
  };
  const keyUp = (e: KeyboardEvent<HTMLInputElement>) => {
    if (seekKeys.includes(e.key)) commit();
  };
  const value = Math.min(max, position ?? 0);
  return {
    position,
    displayDuration,
    timeline,
    canSeek,
    max,
    value,
    begin,
    seek,
    skip,
    commit,
    cancel,
    /** For the range input every view has, also where it is drawn as a ring. */
    input: {
      type: "range" as const,
      "aria-label": t("Oynatma konumu"),
      "aria-valuetext": `${mediaTime(position)} / ${mediaDuration(displayDuration)}`,
      min: 0,
      max,
      step: "any",
      value,
      disabled: !canSeek,
      onBlur: commit,
      onKeyDown: keyDown,
      onKeyUp: keyUp,
      onChange: (e: ChangeEvent<HTMLInputElement>) =>
        seek(Number(e.target.value)),
    },
  };
}
