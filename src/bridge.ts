import { Channel, invoke, isTauri } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import type {
  Settings,
  NotchChange,
  Snapshot,
  Permissions,
  Playlist,
  InstalledApplication,
  LoginStart,
  TransportRequest,
  SearchCover,
  TrackKind,
  TrackResult,
  TrackSource,
  UpdateStatus,
} from "./types";
import { defaultSettings } from "./settings";

export const desktop = isTauri();
const previewKey = "deskody-preview-v1";
const legacyPreviewKey = "music-optimizer-preview-v1";
function preview(): Snapshot {
  let settings = defaultSettings();
  try {
    const stored =
      localStorage.getItem(previewKey) ??
      localStorage.getItem(legacyPreviewKey);
    // Stored settings without the field predate the introduction.
    if (stored)
      settings = { ...settings, onboardingDone: true, ...JSON.parse(stored) };
    settings.language = settings.language === "tr" ? "tr" : "en";
  } catch {
    /* discard invalid preview state */
  }
  return {
    settings,
    status: {
      enabled: false,
      context: {
        app: "",
        appId: "",
        title: "",
        url: null,
        document: null,
        isBrowser: false,
        otherAudio: null,
        source: "",
      },
      player: null,
      decision: "Masaüstü uygulamasında kullanılabilir",
      activeRule: null,
      error: null,
      manualOverride: false,
      bridgeConnected: false,
      activity: [],
    },
    permissions: {
      accessibility: false,
      automation:
        "İzinleri yönetmek ve müziği kontrol etmek için masaüstü uygulamasını açın.",
      platform: "Web önizlemesi",
      capabilities: [],
    },
    players: [],
  };
}
/** Spread on bare areas that move the window where it has no title bar of its own. */
export const dragArea = (platform: string) =>
  desktop && platform === "macOS" ? { "data-tauri-drag-region": true } : {};

export const api = {
  quickChange: (
    change:
      | { kind: "enabled"; enabled: boolean }
      | { kind: "rule"; id: string; enabled: boolean }
      | { kind: "language"; language: "en" | "tr" }
      | { kind: "onboardingDone" }
      | NotchChange,
  ): Promise<Settings> => {
    if (desktop) return invoke("quick_change", { change });
    const settings = preview().settings;
    if (change.kind === "language") settings.language = change.language;
    else if (change.kind === "onboardingDone") settings.onboardingDone = true;
    else if (change.kind === "enabled") settings.enabled = change.enabled;
    else if (change.kind === "notch") settings.notchEnabled = change.enabled;
    else if (change.kind === "notchNowPlaying")
      settings.notchNowPlaying = change.enabled;
    else if (change.kind === "notchLiveAudio")
      settings.notchLiveAudio = change.enabled;
    else if (change.kind === "notchBrowser")
      settings.notchBrowser = change.browser;
    else if (change.kind === "notchFullscreen")
      settings.notchFullscreen = change.enabled;
    else if (change.kind === "rule")
      settings.rules = settings.rules.map((r) =>
        r.id === change.id ? { ...r, enabled: change.enabled } : r,
      );
    localStorage.setItem(previewKey, JSON.stringify(settings));
    return Promise.resolve(settings);
  },
  openMain: (): Promise<void> => invoke("open_main"),
  closePanel: (): Promise<void> => invoke("close_panel"),
  quit: (): Promise<void> => invoke("quit_app"),
  searchTracks: (
    source: TrackSource,
    kind: TrackKind | "all",
    query: string,
    onCover: (cover: SearchCover) => void,
  ): Promise<TrackResult[]> =>
    desktop
      ? invoke("search_tracks", {
          source,
          kind,
          query,
          covers: new Channel(onCover),
        })
      : Promise.reject(
          new Error("Şarkı aramak için Deskody masaüstü uygulamasını aç."),
        ),
  applications: (): Promise<InstalledApplication[]> =>
    desktop
      ? invoke("list_applications")
      : Promise.reject(
          new Error(
            "Bilgisayarındaki uygulamaları görmek için masaüstü uygulamasını aç.",
          ),
        ),
  /** Data URIs by application; empty where the system offers none. */
  icons: (ids: string[]): Promise<Record<string, string>> =>
    desktop
      ? invoke<Record<string, string>>("application_icons", { ids }).then(
          (found) => found ?? {},
        )
      : Promise.resolve({}),
  /** Data URIs by the address of the music in the rules. */
  covers: (): Promise<Record<string, string>> =>
    desktop
      ? invoke<Record<string, string>>("rule_covers").then(
          (found) => found ?? {},
        )
      : Promise.resolve({}),
  keepCover: (music: string, artwork: string): Promise<void> =>
    desktop ? invoke("keep_cover", { music, artwork }) : Promise.resolve(),
  openSource: (): Promise<void> => invoke("open_source"),
  snapshot: (): Promise<Snapshot> =>
    desktop ? invoke("get_snapshot") : Promise.resolve(preview()),
  save: async (settings: Settings): Promise<Settings> => {
    if (desktop) return invoke("save_settings", { settings });
    localStorage.setItem(previewKey, JSON.stringify(settings));
    return settings;
  },
  permission: (kind: string): Promise<Permissions> =>
    invoke("request_permission", { kind }),
  transport: (request: TransportRequest): Promise<void> =>
    invoke("media_transport", { request }),
  like: (playerId: string, trackId: string, liked: boolean): Promise<void> =>
    invoke("like_track", { request: { playerId, trackId, liked } }),
  /** The user's playlists on the player, with those that hold the song marked. */
  playlists: (playerId: string, trackId: string): Promise<Playlist[]> =>
    invoke("list_playlists", { playerId, trackId }),
  saveToPlaylist: (
    playerId: string,
    trackId: string,
    playlist: string,
  ): Promise<void> =>
    invoke("save_to_playlist", { request: { playerId, trackId, playlist } }),
  observeMedia: (): Promise<void> =>
    desktop ? invoke("observe_media") : Promise.resolve(),
  media: (action: string): Promise<void> => invoke("media_action", { action }),
  refresh: (): Promise<void> =>
    desktop ? invoke("refresh_status") : Promise.resolve(),
  token: (): Promise<string> => invoke("get_pairing_token"),
  /** A browser with the old key is refused at once. */
  renewToken: (): Promise<string> => invoke("renew_pairing_token"),
  /** Opens the package of this release in the browser, which downloads it. */
  openExtensionPage: (): Promise<void> => invoke("open_extension_page"),
  /** Null where the package cannot update itself. */
  updateStatus: async (): Promise<UpdateStatus | null> =>
    desktop ? ((await invoke<UpdateStatus>("update_status")) ?? null) : null,
  checkUpdate: (): Promise<UpdateStatus | null> => invoke("check_update"),
  /** Restarts Deskody when it succeeds; failures arrive through `onUpdate`. */
  installUpdate: (): Promise<void> => invoke("install_update"),
  /** Null where Deskody cannot start by itself. */
  loginStart: async (): Promise<LoginStart | null> =>
    desktop ? ((await invoke<LoginStart>("login_start")) ?? null) : null,
  setLoginStart: (enabled: boolean): Promise<LoginStart | null> =>
    invoke("set_login_start", { enabled }),
  onUpdate: (callback: (status: UpdateStatus) => void) =>
    desktop
      ? listen<UpdateStatus>("deskody://update", (e) => callback(e.payload))
      : Promise.resolve(() => {}),
  onUpdateRequest: (callback: () => void) =>
    desktop
      ? listen("deskody://update-requested", () => callback())
      : Promise.resolve(() => {}),
  spotify: (disconnect = false): Promise<void> =>
    invoke("spotify_connect", { disconnect }),
  subscribe: (callback: (s: Snapshot) => void) =>
    desktop
      ? listen<Snapshot>("deskody://status", (event) => callback(event.payload))
      : Promise.resolve(() => {}),
};
