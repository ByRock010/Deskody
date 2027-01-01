export type Language = "en" | "tr";
export type Provider = "spotify" | "system";
export interface InstalledApplication {
  id: string;
  name: string;
  aliases: string[];
}
export type Matcher =
  | {
      kind: "app" | "domain" | "title" | "fileExtension";
      value: string;
    }
  | { kind: "apps"; value: InstalledApplication[] };
export type TrackSource = "spotify" | "youtubeMusic";
export interface SearchCover {
  urls: string[];
  artwork: string;
}
export type TrackKind = "track" | "video" | "album" | "playlist";
export interface TrackResult {
  kind: TrackKind;
  title: string;
  artist: string;
  url: string;
}
export type Action =
  | { kind: "pause" }
  | { kind: "play"; playlist: string | null; trackLabel?: string };
export interface Rule {
  id: string;
  name: string;
  enabled: boolean;
  priority: number;
  matcher: Matcher;
  action: Action;
}
export const notchBrowsers = {
  chrome: "Google Chrome",
  brave: "Brave",
  edge: "Microsoft Edge",
  firefox: "Firefox",
  chromium: "Chromium",
  arc: "Arc",
  vivaldi: "Vivaldi",
  opera: "Opera",
} as const;
export type NotchChange =
  | {
      kind: "notch" | "notchNowPlaying" | "notchLiveAudio" | "notchFullscreen";
      enabled: boolean;
    }
  | { kind: "notchBrowser"; browser: Settings["notchBrowser"] };
export interface Settings {
  language: Language;
  notchEnabled: boolean;
  notchNowPlaying: boolean;
  notchLiveAudio: boolean;
  notchBrowser: keyof typeof notchBrowsers | null;
  notchFullscreen: boolean;
  /** False only until a first installation finishes or skips the introduction. */
  onboardingDone: boolean;
  version: number;
  enabled: boolean;
  provider: Provider;
  spotifyWeb: boolean;
  spotifyClientId: string;
  targetPlayer: string;
  pollMs: number;
  settleMs: number;
  fadeMs: number;
  pauseOnOtherAudio: boolean;
  pauseOnLock: boolean;
  browserBridge: boolean;
  rules: Rule[];
}
export interface Context {
  app: string;
  appId: string;
  title: string;
  url: string | null;
  document: string | null;
  isBrowser: boolean;
  otherAudio: boolean | null;
  browserAudio?: boolean | null;
  callAudio?: boolean;
  source: string;
}
export interface Player {
  id: string;
  name: string;
  playing: boolean | null;
  volume: number | null;
  track: string;
  artist: string;
  canPlay: boolean;
  canPause: boolean;
  canOpenUri: boolean;
  trackId?: string;
  artwork?: string | null;
  duration?: number | null;
  displayDuration?: number | null;
  position?: number | null;
  sampledAt?: number | null;
  canSeek?: boolean;
  canNext?: boolean;
  canPrevious?: boolean;
  canQueue?: boolean;
  canSave?: boolean;
  /** Absent when the player cannot tell. */
  liked?: boolean;
  /** Both absent when the player cannot tell or change them. */
  shuffle?: boolean;
  repeat?: "off" | "all" | "one";
  canRepeatOne?: boolean;
}
/** A playlist the user can add songs to. */
export interface Playlist {
  id: string;
  title: string;
  /** The song is already in it, as far as the player tells. */
  saved?: boolean;
}
/** Something the user can start again; mirrors `MusicItem` in model.rs. */
export interface MusicItem {
  kind: "all" | "track" | "video" | "album" | "playlist";
  title: string;
  artist: string;
  url: string;
}
export interface Permissions {
  accessibility: boolean;
  automation: string;
  platform: string;
  capabilities: { name: string; available: boolean; detail: string }[];
  /** macOS consents, published while the introduction is open. */
  grants?: Grant[];
}
export interface Grant {
  kind: "spotify" | "browser" | "audio";
  name: string;
  state: "undetermined" | "granted" | "denied";
}
export interface Status {
  enabled: boolean;
  context: Context;
  lastContext?: Context | null;
  player: Player | null;
  decision: string;
  activeRule: string | null;
  error: string | null;
  manualOverride: boolean;
  mediaInterrupted?: boolean;
  bridgeConnected: boolean;
  activity: ActivityEntry[];
  /** What "always play this here" in the notch would save. */
  keep?: { music: MusicItem; kept: boolean };
}
export interface Snapshot {
  settings: Settings;
  status: Status;
  permissions: Permissions;
  players: Player[];
}

export interface ActivityEntry {
  time: number;
  message: string;
  level: string;
  playback?: {
    app: string;
    reason: string;
    ruleName: boolean;
    player: string;
    action: string;
  };
}

export type TransportAction =
  | { kind: "next" | "previous" }
  | { kind: "seek"; position: number; trackId: string }
  | { kind: "shuffle"; on: boolean }
  | { kind: "repeat"; mode: "off" | "all" | "one" };
export interface TransportRequest {
  playerId: string;
  action: TransportAction;
}

/** Null on systems whose packages cannot update themselves. */
export interface UpdateStatus {
  version: string | null;
  phase: "idle" | "downloading" | "installing";
  progress: number | null;
  error: string | null;
}

/** Kept by the system; "blocked" was switched off in System Settings. */
export type LoginStart = "off" | "on" | "blocked";
