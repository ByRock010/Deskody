import { useEffect, useId, useRef, useState } from "react";
import {
  Check,
  Disc3,
  ListMusic,
  Music2,
  Search,
  Video,
  X,
} from "lucide-react";
import { api } from "./bridge";
import { t } from "./i18n";
import type { TrackKind, TrackResult, TrackSource } from "./types";

const kinds: Record<
  TrackKind,
  { plural: string; label: string; icon: typeof Music2 }
> = {
  track: { plural: "Şarkılar", label: "Şarkı", icon: Music2 },
  video: { plural: "Videolar", label: "Video", icon: Video },
  album: { plural: "Albümler", label: "Albüm", icon: Disc3 },
  playlist: { plural: "Listeler", label: "Liste", icon: ListMusic },
};

export function TrackPicker({
  source,
  selected,
  onSelect,
}: {
  source: TrackSource;
  selected?: string;
  /** With the cover the list showed, if it had arrived. */
  onSelect: (track: TrackResult | null, artwork?: string) => void;
}) {
  const [input, setInput] = useState("");
  const [kind, setKind] = useState<TrackKind | "all">("all");
  const [revision, setRevision] = useState(0);
  const [tracks, setTracks] = useState<TrackResult[]>([]);
  const [covers, setCovers] = useState<Record<string, string>>({});
  const [error, setError] = useState("");
  const [pending, setPending] = useState(false);
  const [active, setActive] = useState(-1);
  const query = input.trim();
  const ready = Array.from(query).length >= 2;
  const listId = useId();
  const field = useRef<HTMLInputElement>(null);

  useEffect(() => {
    if (!ready) return;
    let stale = false;
    const timer = window.setTimeout(async () => {
      try {
        const result = await api.searchTracks(
          source,
          kind,
          query,
          ({ urls, artwork }) => {
            if (stale) return;
            setCovers((current) => {
              const next = { ...current };
              for (const url of urls) next[url] = artwork;
              return next;
            });
          },
        );
        if (!stale) setTracks(result);
      } catch (e) {
        if (!stale) setError(String(e instanceof Error ? e.message : e));
      } finally {
        if (!stale) setPending(false);
      }
    }, 350);
    return () => {
      stale = true;
      window.clearTimeout(timer);
    };
  }, [source, kind, query, ready, revision]);

  useEffect(() => {
    if (tracks.length && document.activeElement === field.current)
      document.getElementById(listId)?.scrollIntoView({ block: "nearest" });
  }, [tracks, listId]);

  useEffect(() => {
    if (active >= 0)
      document
        .getElementById(`${listId}-${active}`)
        ?.scrollIntoView({ block: "nearest" });
  }, [active, listId]);

  function update(next: string, retry = false) {
    setInput(next);
    if (next.trim() === query && !retry) return;
    if (retry) setRevision((n) => n + 1);
    setTracks([]);
    setCovers({});
    setActive(-1);
    setError("");
    setPending(Array.from(next.trim()).length >= 2);
  }
  function filter(next: TrackKind | "all") {
    if (next === kind) return;
    setKind(next);
    update(input, true);
  }
  function choose(track: TrackResult | null) {
    const artwork = track ? covers[track.url] : undefined;
    update("");
    onSelect(track, artwork);
    field.current?.focus();
  }

  return (
    <section className="track-picker" aria-label={t("Müzik seçimi")}>
      <div className="application-heading">
        <strong>{t("Müzik ara")}</strong>
        <span>{source === "spotify" ? "Spotify" : "YouTube Music"}</span>
      </div>
      {selected && (
        <div className="application-chips">
          <button
            type="button"
            onClick={() => choose(null)}
            aria-label={t("{} seçimini kaldır", selected)}
          >
            <Check size={14} />
            {selected}
            <X size={14} />
          </button>
        </div>
      )}
      <div className="application-search">
        <Search size={17} aria-hidden="true" />
        <input
          ref={field}
          role="combobox"
          aria-label={t("Şarkı, albüm veya liste ara")}
          aria-autocomplete="list"
          aria-controls={tracks.length ? listId : undefined}
          aria-expanded={!!tracks.length}
          aria-activedescendant={
            active >= 0 ? `${listId}-${active}` : undefined
          }
          autoComplete="off"
          placeholder={t("Şarkı, albüm veya liste ara…")}
          maxLength={120}
          value={input}
          onChange={(e) => update(e.target.value)}
          onKeyDown={(e) => {
            if (e.nativeEvent.isComposing) return;
            if (e.key === "Escape" && input) {
              e.preventDefault();
              e.stopPropagation();
              update("");
            } else if (e.key === "Enter") {
              e.preventDefault();
              if (tracks.length) choose(tracks[Math.max(0, active)]);
              else if (error) update(input, true);
            } else if (
              tracks.length &&
              (e.key === "ArrowDown" || e.key === "ArrowUp")
            ) {
              e.preventDefault();
              setActive(
                e.key === "ArrowDown"
                  ? (active + 1) % tracks.length
                  : active <= 0
                    ? tracks.length - 1
                    : active - 1,
              );
            }
          }}
        />
        {input && (
          <button
            className="icon-button"
            type="button"
            aria-label={t("Aramayı temizle")}
            onClick={() => {
              update("");
              field.current?.focus();
            }}
          >
            <X size={15} />
          </button>
        )}
      </div>
      {ready && (
        <div className="track-kinds" role="group" aria-label={t("Sonuç türü")}>
          {(["all", ...Object.keys(kinds)] as (TrackKind | "all")[])
            // Spotify's search returns no videos.
            .filter((k) => k !== "video" || source !== "spotify")
            .map((k) => (
              <button
                type="button"
                key={k}
                aria-pressed={k === kind}
                onMouseDown={(e) => e.preventDefault()}
                onClick={() => filter(k)}
              >
                {t(k === "all" ? "Tümü" : kinds[k].plural)}
              </button>
            ))}
        </div>
      )}
      {query && !tracks.length && (
        <div className="application-hint" role="status">
          {!ready ? (
            t("En az 2 karakter gir.")
          ) : pending ? (
            t("Aranıyor…")
          ) : error ? (
            <>
              {t(error)}{" "}
              <button
                className="text-button"
                type="button"
                onClick={() => update(input, true)}
              >
                {t("Tekrar dene")}
              </button>
            </>
          ) : (
            t("Sonuç bulunamadı. Farklı bir ad dene.")
          )}
        </div>
      )}
      {!!tracks.length && (
        <div
          className="application-list"
          role="listbox"
          id={listId}
          aria-label={t("Arama sonuçları")}
        >
          {tracks.map((track, index) => {
            const { icon: Icon, label } = kinds[track.kind];
            return (
              <button
                type="button"
                key={track.url}
                id={`${listId}-${index}`}
                role="option"
                aria-selected={index === active}
                tabIndex={-1}
                className={`application-option ${index === active ? "selected" : ""}`}
                onMouseDown={(e) => e.preventDefault()}
                onClick={() => choose(track)}
              >
                <span className="track-cover" aria-hidden="true">
                  <Icon size={18} />
                  {covers[track.url] && (
                    <img
                      src={covers[track.url]}
                      width={40}
                      height={40}
                      alt=""
                      draggable={false}
                      onError={(e) => {
                        e.currentTarget.hidden = true;
                      }}
                    />
                  )}
                </span>
                <span className="track-result-text">
                  <strong>{track.title}</strong>
                  <small>
                    {(kind === "all"
                      ? [t(label), track.artist]
                      : [track.artist]
                    )
                      .filter(Boolean)
                      .join(" · ")}
                  </small>
                </span>
              </button>
            );
          })}
        </div>
      )}
    </section>
  );
}
