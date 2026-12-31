use crate::model::*;
use axum::{
    extract::{DefaultBodyLimit, State},
    http::{HeaderMap, StatusCode},
    response::IntoResponse,
    routing::{get, post},
    Json, Router,
};
use hmac::{Hmac, Mac};
use serde::{Deserialize, Serialize};
use std::{
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc, Mutex,
    },
    time::{Duration, Instant},
};
use subtle::ConstantTimeEq;

pub const PORT: u16 = 43827;
use crate::model::YOUTUBE_MUSIC;
const TTL: Duration = Duration::from_secs(8);
const RELOAD: &str = "Deskody Bridge’i tarayıcıda yeniden yükleyip sayfayı yenileyin";

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct BrowserContext {
    pub url: Option<String>,
    pub title: String,
    pub focused: bool,
    pub audible: bool,
    pub music_playing: Option<bool>,
    #[serde(default)]
    pub music_present: bool,
    #[serde(default)]
    pub music_can_open: bool,
    #[serde(default)]
    pub music_transition: bool,
    pub music_volume: Option<f64>,
    pub music_title: String,
    #[serde(default)]
    pub music: Option<Player>,
    pub acknowledged: Option<String>,
    pub command_error: Option<String>,
    /// Only after a command that asks for something.
    #[serde(default)]
    pub command_result: Option<CommandResult>,
}
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct CommandResult {
    #[serde(default)]
    pub playlists: Vec<Playlist>,
    #[serde(default)]
    pub collection: Vec<SavedMusic>,
    #[serde(default)]
    pub upcoming: Vec<SavedMusic>,
    #[serde(default)]
    pub suggestions: Vec<SavedMusic>,
    #[serde(default)]
    pub lyrics: Option<Lyrics>,
}

#[derive(Clone, Debug, Default, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BrowserCommand {
    pub id: String,
    pub action: String,
    pub volume: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub url: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub fade_ms: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub pause: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub position: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub track_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub liked: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub playlist: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub shuffle: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub repeat: Option<Repeat>,
    /// Asks `upcoming` to name each place in the queue.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub entries: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub entry: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub after: Option<String>,
    /// Asks `suggestions` for the songs after those it gave last.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub more: Option<bool>,
}
impl BrowserCommand {
    /// Waits for YouTube Music's servers, not just for the page.
    fn is_slow(&self) -> bool {
        self.url.is_some()
            || matches!(
                self.action.as_str(),
                "transition"
                    | "playlists"
                    | "save"
                    | "collection"
                    | "suggestions"
                    | "lyrics"
                    | "queuePlay"
            )
    }
}

/// The Chromium package published with this version of the app.
pub fn download_url() -> Result<String> {
    let manifest: serde_json::Value =
        serde_json::from_str(include_str!("../../browser-extension/manifest.json"))?;
    let extension = manifest["version"].as_str().unwrap_or_default();
    Ok(format!(
        "https://github.com/ByRock010/Deskody/releases/download/v{}/Deskody-Bridge-{extension}-Chromium.zip",
        env!("CARGO_PKG_VERSION")
    ))
}

#[derive(Default)]
pub struct Bridge {
    pub enabled: bool,
    pub error: Option<String>,
    token: String,
    path: PathBuf,
    sample: Option<(Instant, BrowserContext)>,
    command: Option<(Instant, BrowserCommand)>,
    command_changed: Arc<tokio::sync::Notify>,
}
pub type SharedBridge = Arc<Mutex<Bridge>>;

impl Bridge {
    pub fn load(directory: &Path, enabled: bool) -> Result<Self> {
        let path = directory.join("browser-token");
        let token = match std::fs::read_to_string(&path) {
            Ok(token) if token.len() == 64 && token.bytes().all(|b| b.is_ascii_hexdigit()) => token,
            Ok(_) => return Err(err("Tarayıcı eşleştirme anahtarı bozuk")),
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => create_token(&path)?,
            Err(e) => return Err(e.into()),
        };
        Ok(Self {
            enabled,
            token,
            path,
            ..Self::default()
        })
    }
    /// Replaces the pairing key. A browser with the old one is refused at once.
    pub fn renew(&mut self) -> Result<String> {
        self.token = create_token(&self.path)?;
        self.sample = None;
        self.command = None;
        self.command_changed.notify_waiters();
        Ok(self.token())
    }
    pub fn token(&self) -> String {
        self.token.clone()
    }
    pub fn sample(&self) -> Option<BrowserContext> {
        if !self.enabled {
            return None;
        }
        self.sample
            .as_ref()
            .filter(|(at, _)| at.elapsed() < TTL)
            .map(|(_, c)| c.clone())
    }
    pub fn set_enabled(&mut self, enabled: bool) {
        self.enabled = enabled;
        if !enabled {
            self.sample = None;
            self.command = None;
            self.command_changed.notify_waiters();
        }
    }
    fn accept(&mut self, context: BrowserContext) -> Option<BrowserCommand> {
        self.sample = Some((Instant::now(), context));
        self.pending_command()
    }
    fn pending_command(&self) -> Option<BrowserCommand> {
        self.command
            .as_ref()
            .filter(|(at, command)| {
                at.elapsed()
                    < if command.is_slow() {
                        Duration::from_secs(18)
                    } else {
                        Duration::from_secs(4)
                    }
            })
            .map(|(_, c)| c.clone())
    }
}

fn valid_playlist(id: &str) -> bool {
    (2..=256).contains(&id.len())
        && id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
}

fn create_token(path: &Path) -> Result<String> {
    let token = format!(
        "{}{}",
        uuid::Uuid::new_v4().simple(),
        uuid::Uuid::new_v4().simple()
    );
    crate::config::atomic_write(path, token.as_bytes())?;
    Ok(token)
}

/// Neither a web page nor a name that merely resolves to this computer.
fn local(headers: &HeaderMap) -> bool {
    let origin = headers
        .get("origin")
        .and_then(|h| h.to_str().ok())
        .unwrap_or("");
    if !(origin.is_empty()
        || origin.starts_with("chrome-extension://")
        || origin.starts_with("moz-extension://"))
    {
        return false;
    }
    let host = headers
        .get("host")
        .and_then(|h| h.to_str().ok())
        .unwrap_or("");
    host == format!("127.0.0.1:{PORT}")
}

fn authorized(headers: &HeaderMap, token: &str) -> bool {
    if !local(headers) {
        return false;
    }
    let supplied = headers
        .get("authorization")
        .and_then(|h| h.to_str().ok())
        .and_then(|h| h.strip_prefix("Bearer "))
        .unwrap_or("");
    supplied.as_bytes().ct_eq(token.as_bytes()).into()
}

/// Proves that this is the paired app before the extension sends the key or a tab.
/// Another program could own the port while Deskody is closed.
async fn hello(State(bridge): State<SharedBridge>, headers: HeaderMap) -> impl IntoResponse {
    let Ok(bridge) = bridge.lock() else {
        return (StatusCode::INTERNAL_SERVER_ERROR, String::new());
    };
    if !bridge.enabled || !local(&headers) {
        return (StatusCode::UNAUTHORIZED, String::new());
    }
    let nonce = headers
        .get("x-deskody-nonce")
        .map(|v| v.as_bytes())
        .filter(|v| v.len() == 64 && v.iter().all(u8::is_ascii_hexdigit));
    let (Some(nonce), Ok(mut mac)) = (
        nonce,
        Hmac::<sha2::Sha256>::new_from_slice(bridge.token.as_bytes()),
    ) else {
        return (StatusCode::BAD_REQUEST, String::new());
    };
    mac.update(b"deskody-bridge:");
    mac.update(nonce);
    let proof = mac.finalize().into_bytes();
    (StatusCode::OK, format!("{proof:x}"))
}

async fn context(
    State(bridge): State<SharedBridge>,
    headers: HeaderMap,
    Json(mut context): Json<BrowserContext>,
) -> impl IntoResponse {
    let Ok(mut bridge) = bridge.lock() else {
        return (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(None::<BrowserCommand>),
        )
            .into_response();
    };
    if !bridge.enabled || !authorized(&headers, &bridge.token) {
        return (StatusCode::UNAUTHORIZED, Json(None::<BrowserCommand>)).into_response();
    }
    if context.title.len() > 2048
        || context.music_title.len() > 2048
        || context
            .command_error
            .as_ref()
            .is_some_and(|s| s.len() > 1000)
        || context.acknowledged.as_ref().is_some_and(|s| s.len() > 80)
        || context.command_result.as_ref().is_some_and(|result| {
            result.playlists.len() > 200
                || result.collection.len() > 200
                || result.upcoming.len() > 200
                || result.suggestions.len() > 200
                || result
                    .playlists
                    .iter()
                    .any(|p| !valid_playlist(&p.id) || p.title.len() > 1024)
        })
        || context
            .music_volume
            .is_some_and(|v| !v.is_finite() || !(0.0..=1.0).contains(&v))
    {
        return (StatusCode::BAD_REQUEST, Json(None::<BrowserCommand>)).into_response();
    }
    if let Some(raw) = &context.url {
        if raw.len() > 8192 {
            return (StatusCode::BAD_REQUEST, Json(None::<BrowserCommand>)).into_response();
        }
        let Ok(mut parsed) = url::Url::parse(raw) else {
            return (StatusCode::BAD_REQUEST, Json(None::<BrowserCommand>)).into_response();
        };
        if !matches!(parsed.scheme(), "http" | "https" | "file") {
            return (StatusCode::BAD_REQUEST, Json(None::<BrowserCommand>)).into_response();
        }
        // Queries, fragments and credentials are unnecessary for matching and never retained.
        parsed.set_query(None);
        parsed.set_fragment(None);
        let _ = parsed.set_username("");
        let _ = parsed.set_password(None);
        context.url = Some(parsed.to_string());
    }
    if let Some(music) = &mut context.music {
        if music.track.len() > 2048
            || music.artist.len() > 2048
            || music.track_id.len() > 256
            || music.artwork.as_ref().is_some_and(|v| v.len() > 2048)
        {
            return (StatusCode::BAD_REQUEST, Json(None::<BrowserCommand>)).into_response();
        }
        music.normalize_timeline();
        music.artwork = music
            .artwork
            .take()
            .filter(|v| crate::artwork::allowed_url(v));
    }
    (
        StatusCode::OK,
        [
            ("x-deskody-media-version", "1"),
            ("x-deskody-command-version", "1"),
        ],
        Json(bridge.accept(context)),
    )
        .into_response()
}

// Authenticated, bounded long-poll: no page content, extra permissions or open socket
// protocol. Old extensions keep using commands returned by POST /context.
async fn commands(State(bridge): State<SharedBridge>, headers: HeaderMap) -> impl IntoResponse {
    let after = headers
        .get("x-deskody-after")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("");
    if after.len() > 80 {
        return (StatusCode::BAD_REQUEST, Json(None::<BrowserCommand>)).into_response();
    }
    let changed = {
        let Ok(b) = bridge.lock() else {
            return (
                StatusCode::INTERNAL_SERVER_ERROR,
                Json(None::<BrowserCommand>),
            )
                .into_response();
        };
        if !b.enabled || !authorized(&headers, &b.token) {
            return (StatusCode::UNAUTHORIZED, Json(None::<BrowserCommand>)).into_response();
        }
        b.command_changed.clone()
    };
    let notified = changed.notified();
    tokio::pin!(notified);
    // Register before inspecting the slot, so a command cannot arrive in between.
    notified.as_mut().enable();
    {
        let Ok(b) = bridge.lock() else {
            return (
                StatusCode::INTERNAL_SERVER_ERROR,
                Json(None::<BrowserCommand>),
            )
                .into_response();
        };
        if let Some(command) = b.pending_command().filter(|c| c.id != after) {
            return (StatusCode::OK, Json(Some(command))).into_response();
        }
    }
    let _ = tokio::time::timeout(Duration::from_secs(20), notified).await;
    let Ok(b) = bridge.lock() else {
        return (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(None::<BrowserCommand>),
        )
            .into_response();
    };
    if !b.enabled || !authorized(&headers, &b.token) {
        return (StatusCode::UNAUTHORIZED, Json(None::<BrowserCommand>)).into_response();
    }
    (
        StatusCode::OK,
        Json(b.pending_command().filter(|c| c.id != after)),
    )
        .into_response()
}

fn router(bridge: SharedBridge) -> Router {
    Router::new()
        .route("/hello", get(hello))
        .route("/context", post(context))
        .route("/commands", get(commands))
        // A long library with its cover links is the largest report.
        .layer(DefaultBodyLimit::max(262144))
        .with_state(bridge)
}

pub async fn serve(bridge: SharedBridge) {
    let listener = match tokio::net::TcpListener::bind((std::net::Ipv4Addr::LOCALHOST, PORT)).await
    {
        Ok(l) => l,
        Err(e) => {
            if let Ok(mut b) = bridge.lock() {
                b.error = Some(format!("Tarayıcı köprüsü başlatılamadı: {e}"));
            }
            return;
        }
    };
    if let Err(e) = axum::serve(listener, router(bridge.clone())).await {
        if let Ok(mut b) = bridge.lock() {
            b.error = Some(e.to_string());
        }
    }
}

pub fn command(
    bridge: &SharedBridge,
    action: &str,
    volume: Option<f64>,
    url: Option<&str>,
    cancel: &AtomicU64,
) -> Result<()> {
    let command = BrowserCommand {
        id: uuid::Uuid::new_v4().to_string(),
        action: action.into(),
        volume,
        url: url.map(crate::config::youtube_music_uri).transpose()?,
        fade_ms: None,
        pause: None,
        position: None,
        track_id: None,
        liked: None,
        playlist: None,
        shuffle: None,
        repeat: None,
        ..Default::default()
    };
    send_command(bridge, command, cancel)
}

fn send_command(bridge: &SharedBridge, command: BrowserCommand, cancel: &AtomicU64) -> Result<()> {
    exchange(bridge, command, cancel).map(|_| ())
}
/// Sends a command and waits for the report that acknowledges it.
fn exchange(
    bridge: &SharedBridge,
    command: BrowserCommand,
    cancel: &AtomicU64,
) -> Result<BrowserContext> {
    let generation = cancel.load(Ordering::Relaxed);
    let id = command.id.clone();
    let long = command.is_slow();
    {
        let mut b = bridge
            .lock()
            .map_err(|_| err("Tarayıcı köprüsü kilit hatası"))?;
        if !b.sample().is_some_and(|s| {
            // These can be read before anything has been played.
            if command.url.is_some() || ["collection", "suggestions"].contains(&&*command.action) {
                s.music_present && s.music_can_open
            } else {
                s.music_playing.is_some()
            }
        }) {
            return Err(err(
                "YouTube Music sekmesi ve tarayıcı eklentisi açık olmalı",
            ));
        }
        b.command = Some((Instant::now(), command));
        b.command_changed.notify_waiters();
    }
    let deadline = Instant::now() + Duration::from_secs(if long { 16 } else { 3 });
    loop {
        {
            let mut b = bridge
                .lock()
                .map_err(|_| err("Tarayıcı köprüsü kilit hatası"))?;
            if let Some(sample) = b.sample() {
                if sample.acknowledged.as_deref() == Some(&id) {
                    b.command = None;
                    return match sample.command_error.clone() {
                        Some(error) => Err(err(error)),
                        None => Ok(sample),
                    };
                }
            }
            if !b.enabled
                || cancel.load(Ordering::Relaxed) != generation
                || Instant::now() >= deadline
            {
                b.command = None;
                return Err(err("Tarayıcı medya komutu zaman aşımına uğradı"));
            }
        }
        std::thread::sleep(Duration::from_millis(25));
    }
}

/// Native adapter extended with a specifically paired YouTube Music tab.
pub struct WithBrowser {
    pub native: Box<dyn crate::platform::Platform>,
    pub bridge: SharedBridge,
    pub cancel: Arc<AtomicU64>,
}
impl WithBrowser {
    fn browser_player(&self) -> Option<Player> {
        let s = self.bridge.lock().ok().and_then(|b| b.sample())?;
        if s.music_playing.is_none() && !s.music_present {
            return None;
        }
        Some(Player {
            id: "browser:music.youtube.com".into(),
            name: "YouTube Music · eklenti".into(),
            playing: s.music_playing,
            volume: s.music_volume,
            track: s
                .music
                .as_ref()
                .map(|m| m.track.clone())
                .filter(|v| !v.is_empty())
                .unwrap_or(s.music_title),
            artist: s
                .music
                .as_ref()
                .map(|m| m.artist.clone())
                .unwrap_or_default(),
            track_id: s
                .music
                .as_ref()
                .map(|m| m.track_id.clone())
                .unwrap_or_default(),
            artwork: s.music.as_ref().and_then(|m| m.artwork.clone()),
            duration: s.music.as_ref().and_then(|m| m.duration),
            display_duration: s.music.as_ref().and_then(|m| m.display_duration),
            position: s.music.as_ref().and_then(|m| m.position),
            sampled_at: s.music.as_ref().and_then(|m| m.sampled_at),
            can_seek: s.music.as_ref().is_some_and(|m| m.can_seek),
            can_next: s.music.as_ref().is_some_and(|m| m.can_next),
            can_previous: s.music.as_ref().is_some_and(|m| m.can_previous),
            can_play: true,
            can_pause: true,
            can_open_uri: s.music_can_open,
            can_queue: s.music_can_open && s.music.as_ref().is_some_and(|m| m.can_queue),
            can_save: s.music.as_ref().is_some_and(|m| m.can_save),
            liked: s.music.as_ref().and_then(|m| m.liked),
            shuffle: s.music.as_ref().and_then(|m| m.shuffle),
            repeat: s.music.as_ref().and_then(|m| m.repeat),
            can_repeat_one: s.music.as_ref().is_some_and(|m| m.can_repeat_one),
        })
    }
}
impl WithBrowser {
    /// Asks the page for something that an older extension may not know.
    fn ask(&self, action: &str, track_id: Option<&str>) -> Result<CommandResult> {
        let command = BrowserCommand {
            id: uuid::Uuid::new_v4().to_string(),
            action: action.into(),
            track_id: track_id.map(str::to_owned),
            entries: (action == "upcoming").then_some(true),
            ..Default::default()
        };
        self.exchange_known(command)?
            .command_result
            .ok_or_else(|| err(RELOAD))
    }
    /// An older extension refuses commands it does not know.
    fn exchange_known(&self, command: BrowserCommand) -> Result<BrowserContext> {
        exchange(&self.bridge, command, &self.cancel).map_err(|error| {
            match error.to_string().as_str() {
                "Geçersiz medya komutu" => err(RELOAD),
                _ => error,
            }
        })
    }
}
impl crate::platform::Platform for WithBrowser {
    fn context(&mut self, settings: &Settings) -> Result<Context> {
        let native = self.native.context(settings);
        let sample = self.bridge.lock().ok().and_then(|b| b.sample());
        let mut c = match native {
            Ok(c) => c,
            Err(e) => {
                if sample.as_ref().is_some_and(|s| s.focused) {
                    Context {
                        app: "Browser".into(),
                        is_browser: true,
                        source: "Tarayıcı eklentisi".into(),
                        ..Context::default()
                    }
                } else {
                    return Err(e);
                }
            }
        };
        let youtube_music_selected = settings.target_player == "browser:music.youtube.com"
            && settings.provider == Provider::System;
        if let Some(s) = sample {
            if s.focused && c.is_browser {
                c.url = s.url;
                c.title = s.title;
                c.source = format!("{} + eklenti", c.source);
            }
            c.browser_audio =
                Some(s.audible || (!youtube_music_selected && s.music_playing == Some(true)));
        } else if youtube_music_selected {
            // Native audio cannot distinguish the selected tab from other browser tabs.
            c.browser_audio = None;
        }
        Ok(c)
    }
    fn permissions(&self) -> Permissions {
        self.native.permissions()
    }
    fn request_permission(&self, kind: &str) -> Result<()> {
        self.native.request_permission(kind)
    }
    fn players(&mut self, settings: &Settings) -> Result<Vec<Player>> {
        let native = self.native.players(settings);
        let mut players = if settings.provider == Provider::System
            && settings.target_player == "browser:music.youtube.com"
        {
            native
                .unwrap_or_default()
                .into_iter()
                .filter(|p| !crate::platform::browser_app(&p.id, &p.name))
                .collect()
        } else {
            native?
        };
        if let Some(player) = self.browser_player() {
            players.push(player);
        }
        Ok(players)
    }
    fn selected_player(&mut self, settings: &Settings) -> Result<Option<Player>> {
        if settings.provider == Provider::System
            && settings.target_player == "browser:music.youtube.com"
        {
            Ok(self.browser_player())
        } else {
            self.native.selected_player(settings)
        }
    }
    fn play(&mut self, player: &str, uri: Option<&str>) -> Result<()> {
        if player == "browser:music.youtube.com" {
            command(
                &self.bridge,
                if uri.is_some() { "open" } else { "play" },
                None,
                uri,
                &self.cancel,
            )
        } else {
            self.native.play(player, uri)
        }
    }
    fn pause(&mut self, player: &str) -> Result<()> {
        if player == "browser:music.youtube.com" {
            command(&self.bridge, "pause", None, None, &self.cancel)
        } else {
            self.native.pause(player)
        }
    }
    fn volume(&mut self, player: &str, value: f64) -> Result<()> {
        if player == "browser:music.youtube.com" {
            command(&self.bridge, "volume", Some(value), None, &self.cancel)
        } else {
            self.native.volume(player, value)
        }
    }
    fn transition(
        &mut self,
        player: &Player,
        uri: Option<&str>,
        pause: bool,
        fade_ms: u64,
    ) -> Option<Result<()>> {
        if player.id != "browser:music.youtube.com" {
            return None;
        }
        Some((|| {
            if !self
                .bridge
                .lock()
                .ok()
                .and_then(|b| b.sample())
                .is_some_and(|s| s.music_transition)
            {
                return Err(err("YouTube Music için güncel Deskody Bridge eklentisini yükleyip sayfayı yenileyin"));
            }
            send_command(
                &self.bridge,
                BrowserCommand {
                    id: uuid::Uuid::new_v4().to_string(),
                    action: "transition".into(),
                    volume: player.volume,
                    url: uri.map(crate::config::youtube_music_uri).transpose()?,
                    fade_ms: Some(fade_ms),
                    pause: Some(pause),
                    position: None,
                    track_id: None,
                    liked: None,
                    playlist: None,
                    shuffle: None,
                    repeat: None,
                    ..Default::default()
                },
                &self.cancel,
            )
        })())
    }
    fn transport(&mut self, player: &str, action: &TransportAction) -> Result<()> {
        if player != "browser:music.youtube.com" {
            return self.native.transport(player, action);
        }
        let mut command = BrowserCommand {
            id: uuid::Uuid::new_v4().to_string(),
            ..Default::default()
        };
        command.action = match action {
            TransportAction::Next => "next",
            TransportAction::Previous => "previous",
            TransportAction::Seek { position, track_id } => {
                command.position = Some(*position);
                command.track_id = Some(track_id.clone());
                "seek"
            }
            TransportAction::Shuffle { on } => {
                command.shuffle = Some(*on);
                "shuffle"
            }
            TransportAction::Repeat { mode } => {
                command.repeat = Some(*mode);
                "repeat"
            }
        }
        .into();
        send_command(&self.bridge, command, &self.cancel)
    }
    fn queue(&mut self, player: &str, uri: &str) -> Result<()> {
        if player == YOUTUBE_MUSIC {
            command(&self.bridge, "queue", None, Some(uri), &self.cancel)
        } else {
            self.native.queue(player, uri)
        }
    }
    fn liked(&mut self, player: &Player) -> Option<bool> {
        if player.id == YOUTUBE_MUSIC {
            player.liked
        } else {
            self.native.liked(player)
        }
    }
    fn set_liked(&mut self, player: &str, track_id: &str, liked: bool) -> Result<()> {
        if player != YOUTUBE_MUSIC {
            return self.native.set_liked(player, track_id, liked);
        }
        send_command(
            &self.bridge,
            BrowserCommand {
                id: uuid::Uuid::new_v4().to_string(),
                action: "like".into(),
                track_id: Some(track_id.to_owned()),
                liked: Some(liked),
                playlist: None,
                shuffle: None,
                repeat: None,
                position: None,
                url: None,
                volume: None,
                fade_ms: None,
                pause: None,
                ..Default::default()
            },
            &self.cancel,
        )
    }
    fn playlists(&mut self, player: &str, track_id: &str) -> Result<Vec<Playlist>> {
        if player != YOUTUBE_MUSIC {
            return self.native.playlists(player, track_id);
        }
        let command = BrowserCommand {
            id: uuid::Uuid::new_v4().to_string(),
            action: "playlists".into(),
            track_id: Some(track_id.to_owned()),
            ..Default::default()
        };
        exchange(&self.bridge, command, &self.cancel)?
            .command_result
            .map(|result| result.playlists)
            // Acknowledged without an answer: the browser still runs the background
            // script of an older extension version.
            .ok_or_else(|| err(RELOAD))
    }
    fn save(&mut self, player: &str, track_id: &str, playlist: &str) -> Result<()> {
        if player != YOUTUBE_MUSIC {
            return self.native.save(player, track_id, playlist);
        }
        if !valid_playlist(playlist) {
            return Err(err("Geçersiz müzik hedefi"));
        }
        let command = BrowserCommand {
            id: uuid::Uuid::new_v4().to_string(),
            action: "save".into(),
            track_id: Some(track_id.to_owned()),
            playlist: Some(playlist.to_owned()),
            ..Default::default()
        };
        send_command(&self.bridge, command, &self.cancel)
    }
    fn collection(&mut self, player: &str) -> Result<Vec<SavedMusic>> {
        if player != YOUTUBE_MUSIC {
            return self.native.collection(player);
        }
        let answer = self.ask("collection", None)?.collection;
        Ok(answer.into_iter().filter_map(SavedMusic::checked).collect())
    }
    fn upcoming(&mut self, player: &str) -> Result<Vec<SavedMusic>> {
        if player != YOUTUBE_MUSIC {
            return self.native.upcoming(player);
        }
        let songs = self.ask("upcoming", None)?.upcoming;
        Ok(songs
            .into_iter()
            .filter_map(SavedMusic::checked_song)
            .collect())
    }
    fn suggestions(&mut self, player: &str, more: bool) -> Result<Vec<SavedMusic>> {
        if player != YOUTUBE_MUSIC {
            return self.native.suggestions(player, more);
        }
        let command = BrowserCommand {
            id: uuid::Uuid::new_v4().to_string(),
            action: "suggestions".into(),
            more: more.then_some(true),
            ..Default::default()
        };
        let answer = self.exchange_known(command)?.command_result;
        let songs = answer.ok_or_else(|| err(RELOAD))?.suggestions;
        Ok(songs
            .into_iter()
            .filter_map(SavedMusic::checked_song)
            .collect())
    }
    fn edit_queue(&mut self, player: &str, entry: &str, edit: &QueueEdit) -> Result<()> {
        if player != YOUTUBE_MUSIC {
            return self.native.edit_queue(player, entry, edit);
        }
        let (action, after) = match edit {
            QueueEdit::Play => ("queuePlay", None),
            QueueEdit::Move { after } => ("queueMove", after.clone()),
            QueueEdit::Remove => ("queueRemove", None),
        };
        self.exchange_known(BrowserCommand {
            id: uuid::Uuid::new_v4().to_string(),
            action: action.into(),
            entry: Some(entry.to_owned()),
            after,
            ..Default::default()
        })
        .map(|_| ())
    }
    fn lyrics(&mut self, player: &str, track_id: &str) -> Result<Lyrics> {
        if player != YOUTUBE_MUSIC {
            return self.native.lyrics(player, track_id);
        }
        self.ask("lyrics", Some(track_id))?
            .lyrics
            .map(Lyrics::checked)
            .ok_or_else(|| err(RELOAD))
    }
    fn media_key(&mut self) -> Result<()> {
        self.native.media_key()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Asks a YouTube Music tab whose extension answers `action` with `result`.
    fn answered<T>(
        action: &'static str,
        error: Option<&str>,
        result: Option<serde_json::Value>,
        ask: impl FnOnce(&mut dyn crate::platform::Platform) -> T,
    ) -> T {
        use crate::platform::Platform;
        struct Native;
        impl Platform for Native {
            fn context(&mut self, _: &Settings) -> Result<Context> {
                unreachable!()
            }
            fn permissions(&self) -> Permissions {
                unreachable!()
            }
            fn request_permission(&self, _: &str) -> Result<()> {
                unreachable!()
            }
            fn players(&mut self, _: &Settings) -> Result<Vec<Player>> {
                unreachable!()
            }
            fn play(&mut self, _: &str, _: Option<&str>) -> Result<()> {
                unreachable!()
            }
            fn pause(&mut self, _: &str) -> Result<()> {
                unreachable!()
            }
            fn volume(&mut self, _: &str, _: f64) -> Result<()> {
                unreachable!()
            }
            fn media_key(&mut self) -> Result<()> {
                unreachable!()
            }
        }
        let bridge = Arc::new(Mutex::new(Bridge {
            enabled: true,
            ..Bridge::default()
        }));
        // The library can be read before anything has been played in the tab.
        let idle = BrowserContext {
            music_present: true,
            music_can_open: true,
            music_playing: (!["collection", "suggestions"].contains(&action)).then_some(false),
            ..BrowserContext::default()
        };
        bridge.lock().unwrap().accept(idle.clone());
        let page = bridge.clone();
        let error = error.map(str::to_owned);
        let answer = std::thread::spawn(move || loop {
            let command = page.lock().unwrap().pending_command();
            if let Some(command) = command {
                assert_eq!(command.action, action);
                page.lock().unwrap().accept(BrowserContext {
                    acknowledged: Some(command.id),
                    command_error: error,
                    command_result: result.map(|v| serde_json::from_value(v).unwrap()),
                    ..idle
                });
                return;
            }
            std::thread::sleep(Duration::from_millis(5));
        });
        let mut platform = WithBrowser {
            native: Box::new(Native),
            bridge,
            cancel: Arc::default(),
        };
        let found = ask(&mut platform);
        answer.join().unwrap();
        found
    }
    /// How each of them reports an extension that is too old, or a page that failed.
    const FAILURES: [(Option<&str>, &str); 3] = [
        (None, RELOAD),
        (Some("Geçersiz medya komutu"), RELOAD),
        (Some("offline"), "offline"),
    ];

    #[test]
    fn suggestions_keep_only_songs_that_can_be_played() {
        let read = |error, result| {
            answered("suggestions", error, result, |p| {
                p.suggestions(YOUTUBE_MUSIC, true)
            })
        };
        let song = |kind: &str, url: &str| serde_json::json!({"kind": kind, "title": "Next", "artist": "Band", "url": url});
        let good = "https://music.youtube.com/watch?v=aaaaaaaaaaa";
        let answer = serde_json::json!({"suggestions": [
            song("track", good),
            song("track", "https://evil.test/watch?v=aaaaaaaaaaa"),
            song("playlist", "https://music.youtube.com/playlist?list=PLroad"),
        ]});
        let found = read(None, Some(answer)).unwrap();
        assert_eq!(found.len(), 1);
        assert_eq!(found[0].url, good);
        for (error, expected) in FAILURES {
            assert_eq!(read(error, None).unwrap_err().to_string(), expected);
        }
    }
    #[test]
    fn the_queue_keeps_only_songs_that_can_be_played() {
        let read =
            |error, result| answered("upcoming", error, result, |p| p.upcoming(YOUTUBE_MUSIC));
        let song = |kind: &str, title: &str, url: &str| {
            serde_json::json!({"kind": kind, "title": title, "artist": "Band", "url": url,
                "cover": "https://i.ytimg.com/vi/aaaaaaaaaaa/hq720.jpg"})
        };
        let next = "https://music.youtube.com/watch?v=aaaaaaaaaaa";
        let found = read(
            None,
            Some(serde_json::json!({"upcoming": [
                song("track", "Next", next),
                song("track", "", next),
                song("track", "Elsewhere", "https://evil.test/watch?v=aaaaaaaaaaa"),
                song("playlist", "List", "https://music.youtube.com/playlist?list=PLroad"),
            ]})),
        )
        .unwrap();
        assert_eq!(found.len(), 1);
        assert_eq!(
            (found[0].title.as_str(), found[0].url.as_str()),
            ("Next", next)
        );
        assert!(found[0].cover.is_some());
        for (error, expected) in FAILURES {
            assert_eq!(read(error, None).unwrap_err().to_string(), expected);
        }
    }
    #[test]
    fn queue_changes_name_the_place_and_need_a_current_extension() {
        let edits = [
            ("queuePlay", QueueEdit::Play),
            ("queueRemove", QueueEdit::Remove),
            (
                "queueMove",
                QueueEdit::Move {
                    after: Some("4".into()),
                },
            ),
        ];
        for (action, edit) in edits {
            let run = |error| {
                answered(action, error, None, |p| {
                    p.edit_queue(YOUTUBE_MUSIC, "7", &edit)
                })
            };
            run(None).unwrap();
            for (error, expected) in &FAILURES[1..] {
                assert_eq!(run(*error).unwrap_err().to_string(), *expected);
            }
        }
        let song = |entry: &str| {
            serde_json::json!({"kind": "track", "title": "Next", "artist": "Band",
                "url": "https://music.youtube.com/watch?v=aaaaaaaaaaa", "entry": entry})
        };
        let answer = serde_json::json!({"upcoming": [song("7"), song("a b"), song("")]});
        let found = answered("upcoming", None, Some(answer), |p| {
            p.upcoming(YOUTUBE_MUSIC)
        });
        let entries: Vec<_> = found.unwrap().into_iter().map(|s| s.entry).collect();
        assert_eq!(entries, ["7", "", ""]);
        let command = BrowserCommand {
            entry: Some("7".into()),
            ..Default::default()
        };
        let sent = serde_json::to_value(command).unwrap();
        assert_eq!(sent["entry"], "7");
        // An older extension never sees fields it has no use for.
        assert!(sent.get("after").is_none() && sent.get("entries").is_none());
    }
    #[test]
    fn lyrics_are_bounded_text() {
        let read = |error, result| {
            answered("lyrics", error, result, |p| {
                p.lyrics(YOUTUBE_MUSIC, "aaaaaaaaaaa")
            })
        };
        let answer = |text: &str| {
            let lyrics = serde_json::json!({"text": text, "source": "Source: Example\n"});
            Some(serde_json::json!({ "lyrics": lyrics }))
        };
        let found = read(None, answer("First\r\nSecond\u{0}\n\nThird")).unwrap();
        assert_eq!(found.text, "First\nSecond\n\nThird");
        assert_eq!(found.source, "Source: Example");
        let long = read(None, answer(&"a".repeat(30_000))).unwrap();
        assert_eq!(long.text.len(), 20_000);
        assert_eq!(read(None, answer("")).unwrap().text, "");
        // An answer to something else is no answer.
        let other = Some(serde_json::json!({"playlists": []}));
        assert_eq!(read(None, other).unwrap_err().to_string(), RELOAD);
        for (error, expected) in FAILURES {
            assert_eq!(read(error, None).unwrap_err().to_string(), expected);
        }
    }
    #[test]
    fn the_library_needs_a_current_extension_and_keeps_only_playable_music() {
        let read =
            |error, result| answered("collection", error, result, |p| p.collection(YOUTUBE_MUSIC));
        let item = |kind: &str, url: &str| {
            serde_json::json!({"kind": kind, "title": "Road Trip", "artist": "Alex",
                "detail": "58 tracks", "url": url, "cover": "https://evil.test/x"})
        };
        let list = "https://music.youtube.com/playlist?list=PLroad";
        let found = read(
            None,
            Some(serde_json::json!({"collection": [
                item("playlist", list),
                item("playlist", "https://evil.test/playlist?list=PLroad"),
                item("track", "https://music.youtube.com/watch?v=aaaaaaaaaaa"),
            ]})),
        )
        .unwrap();
        assert_eq!(found.len(), 1);
        assert_eq!((found[0].url.as_str(), &found[0].cover), (list, &None));
        for (error, expected) in FAILURES {
            assert_eq!(read(error, None).unwrap_err().to_string(), expected);
        }
    }
    #[test]
    fn extension_download_points_at_this_release() {
        let url = download_url().unwrap();
        let name = url
            .strip_prefix(concat!(
                "https://github.com/ByRock010/Deskody/releases/download/v",
                env!("CARGO_PKG_VERSION"),
                "/Deskody-Bridge-"
            ))
            .and_then(|rest| rest.strip_suffix("-Chromium.zip"))
            .unwrap();
        assert!(name.split('.').count() == 3 && name.split('.').all(|n| n.parse::<u32>().is_ok()));
    }
    #[test]
    fn transition_payload_has_one_atomic_operation_and_optional_legacy_capability() {
        let payload = serde_json::to_value(BrowserCommand {
            id: "transaction".into(),
            action: "transition".into(),
            volume: Some(0.7),
            url: Some("https://music.youtube.com/watch?v=LkoXilp7FPY".into()),
            fade_ms: Some(600),
            pause: Some(false),
            position: None,
            track_id: None,
            liked: None,
            playlist: None,
            shuffle: None,
            repeat: None,
            ..Default::default()
        })
        .unwrap();
        assert_eq!(payload["fadeMs"], 600);
        assert_eq!(payload["pause"], false);
        assert_eq!(payload["volume"], 0.7);
        let mut old = serde_json::to_value(BrowserContext::default()).unwrap();
        old.as_object_mut().unwrap().remove("musicTransition");
        assert!(
            !serde_json::from_value::<BrowserContext>(old)
                .unwrap()
                .music_transition
        );
    }
    #[tokio::test]
    async fn command_channel_authenticates_wakes_and_stops_when_disabled() {
        let bridge = Arc::new(Mutex::new(Bridge {
            enabled: true,
            token: "fixture".into(),
            ..Bridge::default()
        }));
        bridge.lock().unwrap().accept(BrowserContext {
            music_playing: Some(true),
            ..BrowserContext::default()
        });
        let mut headers = HeaderMap::new();
        headers.insert("host", "127.0.0.1:43827".parse().unwrap());
        headers.insert("authorization", "Bearer fixture".parse().unwrap());
        let mut untrusted = headers.clone();
        untrusted.insert("origin", "https://example.com".parse().unwrap());
        assert_eq!(
            commands(State(bridge.clone()), untrusted)
                .await
                .into_response()
                .status(),
            StatusCode::UNAUTHORIZED
        );
        let receiver_bridge = bridge.clone();
        let receiver_headers = headers.clone();
        let receiver = tokio::spawn(async move {
            commands(State(receiver_bridge), receiver_headers)
                .await
                .into_response()
        });
        tokio::task::yield_now().await;
        let sender_bridge = bridge.clone();
        let sender = tokio::task::spawn_blocking(move || {
            command(&sender_bridge, "pause", None, None, &AtomicU64::new(0))
        });
        let response = tokio::time::timeout(Duration::from_secs(1), receiver)
            .await
            .unwrap()
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
        let data = axum::body::to_bytes(response.into_body(), 4096)
            .await
            .unwrap();
        let sent: serde_json::Value = serde_json::from_slice(&data).unwrap();
        assert_eq!(sent["action"], "pause");
        let id = sent["id"].as_str().unwrap();
        headers.insert("x-deskody-after", id.parse().unwrap());
        bridge.lock().unwrap().accept(BrowserContext {
            acknowledged: Some(id.into()),
            music_playing: Some(false),
            ..BrowserContext::default()
        });
        sender.await.unwrap().unwrap();
        let receiver_bridge = bridge.clone();
        let mut receiver = tokio::spawn(async move {
            commands(State(receiver_bridge), headers)
                .await
                .into_response()
        });
        assert!(
            tokio::time::timeout(Duration::from_millis(30), &mut receiver)
                .await
                .is_err()
        );
        bridge.lock().unwrap().set_enabled(false);
        assert_eq!(
            tokio::time::timeout(Duration::from_secs(1), receiver)
                .await
                .unwrap()
                .unwrap()
                .status(),
            StatusCode::UNAUTHORIZED
        );
    }

    #[tokio::test]
    async fn the_app_proves_that_it_knows_the_key_without_revealing_it() {
        let bridge = Arc::new(Mutex::new(Bridge {
            enabled: true,
            token: "a".repeat(64),
            ..Bridge::default()
        }));
        let mut headers = HeaderMap::new();
        headers.insert("host", "127.0.0.1:43827".parse().unwrap());
        headers.insert("x-deskody-nonce", "b".repeat(64).parse().unwrap());
        let ask = |headers: &HeaderMap| hello(State(bridge.clone()), headers.clone());
        let answer = ask(&headers).await.into_response();
        assert_eq!(answer.status(), StatusCode::OK);
        let body = axum::body::to_bytes(answer.into_body(), 4096)
            .await
            .unwrap();
        // HMAC-SHA256 computed independently (Python's hmac module).
        assert_eq!(
            body,
            "9802560e09a04d9112086344ef9e4135bb41e1037db8a16dbec92710c46c7db4"
        );
        for (name, value, status) in [
            ("origin", "https://example.com", StatusCode::UNAUTHORIZED),
            ("host", "evil.example:43827", StatusCode::UNAUTHORIZED),
            ("x-deskody-nonce", "short", StatusCode::BAD_REQUEST),
        ] {
            let mut changed = headers.clone();
            changed.insert(name, value.parse().unwrap());
            assert_eq!(ask(&changed).await.into_response().status(), status);
        }
        bridge.lock().unwrap().set_enabled(false);
        assert_eq!(
            ask(&headers).await.into_response().status(),
            StatusCode::UNAUTHORIZED
        );
    }
    #[tokio::test]
    async fn the_running_server_answers_the_check_without_a_key() {
        let directory = tempfile::tempdir().unwrap();
        let bridge = Bridge::load(directory.path(), true).unwrap();
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let address = listener.local_addr().unwrap();
        let app = router(Arc::new(Mutex::new(bridge)));
        tokio::spawn(async move { axum::serve(listener, app).await.unwrap() });
        let ask = |path: &str| {
            reqwest::Client::new()
                .get(format!("http://{address}{path}"))
                .header("host", "127.0.0.1:43827")
                .header("x-deskody-nonce", "b".repeat(64))
                .send()
        };
        let answer = ask("/hello").await.unwrap();
        assert_eq!(answer.status().as_u16(), 200);
        assert_eq!(answer.text().await.unwrap().len(), 64);
        assert_eq!(ask("/commands").await.unwrap().status().as_u16(), 401);
    }
    #[tokio::test]
    async fn a_new_key_replaces_the_old_one_at_once_and_after_a_restart() {
        let directory = tempfile::tempdir().unwrap();
        let bridge = Bridge::load(directory.path(), true).unwrap();
        let old = bridge.token();
        let bridge = Arc::new(Mutex::new(bridge));
        bridge.lock().unwrap().accept(BrowserContext::default());
        let ask = |key: &str| {
            let mut headers = HeaderMap::new();
            headers.insert("host", "127.0.0.1:43827".parse().unwrap());
            headers.insert("authorization", format!("Bearer {key}").parse().unwrap());
            tokio::spawn(commands_response(bridge.clone(), headers))
        };
        // A request that is already waiting must not outlive its key either.
        let waiting = ask(&old);
        tokio::task::yield_now().await;
        let new = bridge.lock().unwrap().renew().unwrap();
        assert_ne!(old, new);
        assert!(new.len() == 64 && new.bytes().all(|b| b.is_ascii_hexdigit()));
        assert!(bridge.lock().unwrap().sample().is_none());
        for request in [waiting, ask(&old)] {
            let status = tokio::time::timeout(Duration::from_secs(1), request)
                .await
                .unwrap()
                .unwrap();
            assert_eq!(status, StatusCode::UNAUTHORIZED);
        }
        assert_eq!(Bridge::load(directory.path(), true).unwrap().token(), new);
    }
    async fn commands_response(bridge: SharedBridge, headers: HeaderMap) -> StatusCode {
        commands(State(bridge), headers)
            .await
            .into_response()
            .status()
    }

    #[test]
    fn targeted_browser_metadata_does_not_query_native_players() {
        struct Native;
        impl crate::platform::Platform for Native {
            fn context(&mut self, _: &Settings) -> Result<Context> {
                Ok(Context {
                    other_audio: Some(true),
                    browser_audio: Some(true),
                    call_audio: true,
                    ..Context::default()
                })
            }
            fn permissions(&self) -> Permissions {
                unreachable!()
            }
            fn request_permission(&self, _: &str) -> Result<()> {
                unreachable!()
            }
            fn players(&mut self, _: &Settings) -> Result<Vec<Player>> {
                panic!("interactive YTM command must not query native apps")
            }
            fn play(&mut self, _: &str, _: Option<&str>) -> Result<()> {
                unreachable!()
            }
            fn pause(&mut self, _: &str) -> Result<()> {
                unreachable!()
            }
            fn volume(&mut self, _: &str, _: f64) -> Result<()> {
                unreachable!()
            }
            fn media_key(&mut self) -> Result<()> {
                unreachable!()
            }
        }
        let bridge = Arc::new(Mutex::new(Bridge {
            enabled: true,
            ..Bridge::default()
        }));
        bridge.lock().unwrap().accept(BrowserContext {
            music_playing: Some(false),
            music: Some(Player {
                track_id: "track-a".into(),
                position: Some(118.0),
                duration: Some(120.0),
                ..Player::default()
            }),
            ..BrowserContext::default()
        });
        let mut adapter = WithBrowser {
            native: Box::new(Native),
            bridge,
            cancel: Arc::new(AtomicU64::new(0)),
        };
        let settings = Settings {
            provider: Provider::System,
            target_player: "browser:music.youtube.com".into(),
            ..Settings::default()
        };
        let player = crate::platform::Platform::selected_player(&mut adapter, &settings)
            .unwrap()
            .unwrap();
        assert_eq!(player.track_id, "track-a");
        assert_eq!(player.position, Some(118.0));

        let context = crate::platform::Platform::context(&mut adapter, &settings).unwrap();
        assert_eq!(
            context.browser_audio,
            Some(false),
            "exclude the selected music tab"
        );
        assert_eq!(
            context.other_audio,
            Some(true),
            "retain audio from native apps"
        );
        assert!(context.call_audio, "retain native call signals");
        adapter.bridge.lock().unwrap().set_enabled(false);
        let context = crate::platform::Platform::context(&mut adapter, &settings).unwrap();
        assert_eq!(context.browser_audio, None);
        assert!(context.call_audio);
    }

    #[test]
    fn open_command_carries_the_validated_target_and_waits_for_ack() {
        let bridge = Arc::new(Mutex::new(Bridge {
            enabled: true,
            ..Bridge::default()
        }));
        bridge.lock().unwrap().accept(BrowserContext {
            music_present: true,
            music_can_open: true,
            ..BrowserContext::default()
        });
        let worker_bridge = bridge.clone();
        let handle = std::thread::spawn(move || {
            command(
                &worker_bridge,
                "open",
                None,
                Some("https://music.youtube.com/watch?v=LkoXilp7FPY&list=PLexample&si=tracking"),
                &AtomicU64::new(0),
            )
        });
        let deadline = Instant::now() + Duration::from_secs(2);
        let sent = loop {
            if let Some((_, command)) = &bridge.lock().unwrap().command {
                break command.clone();
            }
            assert!(Instant::now() < deadline);
            std::thread::sleep(Duration::from_millis(5));
        };
        assert_eq!(
            sent.url.as_deref(),
            Some("https://music.youtube.com/watch?v=LkoXilp7FPY&list=PLexample")
        );
        bridge.lock().unwrap().accept(BrowserContext {
            acknowledged: Some(sent.id),
            music_playing: Some(true),
            ..BrowserContext::default()
        });
        handle.join().unwrap().unwrap();
        assert!(bridge.lock().unwrap().command.is_none());
    }
    #[test]
    fn pending_navigation_is_cancelled_by_new_user_commands() {
        let bridge = Arc::new(Mutex::new(Bridge {
            enabled: true,
            ..Bridge::default()
        }));
        bridge.lock().unwrap().accept(BrowserContext {
            music_present: true,
            music_can_open: true,
            ..BrowserContext::default()
        });
        let worker_bridge = bridge.clone();
        let cancel = Arc::new(AtomicU64::new(0));
        let worker_cancel = cancel.clone();
        let handle = std::thread::spawn(move || {
            command(
                &worker_bridge,
                "open",
                None,
                Some("https://music.youtube.com/watch?v=LkoXilp7FPY"),
                &worker_cancel,
            )
        });
        let deadline = Instant::now() + Duration::from_secs(2);
        while bridge.lock().unwrap().command.is_none() {
            assert!(Instant::now() < deadline);
            std::thread::sleep(Duration::from_millis(5));
        }
        cancel.fetch_add(1, Ordering::Relaxed);
        assert!(handle.join().unwrap().is_err());
        assert!(bridge.lock().unwrap().command.is_none());
    }
    #[tokio::test]
    async fn authenticated_context_strips_url_secrets() {
        let bridge = Arc::new(Mutex::new(Bridge {
            enabled: true,
            token: "secret".into(),
            ..Bridge::default()
        }));
        let mut headers = HeaderMap::new();
        headers.insert("host", "127.0.0.1:43827".parse().unwrap());
        headers.insert("authorization", "Bearer secret".parse().unwrap());
        let sample = BrowserContext {
            url: Some("https://user:pass@example.com/notes.pdf?private=yes#page=2".into()),
            music: Some(Player {
                track_id: "track-a".into(),
                duration: Some(120.0),
                position: Some(30.0),
                can_seek: true,
                artwork: Some("http://127.0.0.1/private".into()),
                ..Player::default()
            }),
            ..BrowserContext::default()
        };
        let response = context(State(bridge.clone()), headers, Json(sample))
            .await
            .into_response();
        assert_eq!(response.status(), StatusCode::OK);
        assert_eq!(response.headers()["x-deskody-media-version"], "1");
        let media = bridge.lock().unwrap().sample().unwrap().music.unwrap();
        assert!(media.artwork.is_none());
        assert!(media.can_seek);
        assert_eq!(media.position, Some(30.0));
        assert_eq!(
            bridge.lock().unwrap().sample().unwrap().url.as_deref(),
            Some("https://example.com/notes.pdf")
        );
    }
    #[tokio::test]
    async fn disabled_bridge_does_not_accept_context_even_with_valid_token() {
        let bridge = Arc::new(Mutex::new(Bridge {
            enabled: false,
            token: "secret".into(),
            ..Bridge::default()
        }));
        let mut headers = HeaderMap::new();
        headers.insert("host", "127.0.0.1:43827".parse().unwrap());
        headers.insert("authorization", "Bearer secret".parse().unwrap());
        let response = context(
            State(bridge.clone()),
            headers,
            Json(BrowserContext::default()),
        )
        .await
        .into_response();
        assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
        assert!(bridge.lock().unwrap().sample.is_none());
    }
    #[test]
    fn rejects_web_origins_and_wrong_secret() {
        let mut h = HeaderMap::new();
        h.insert("host", "127.0.0.1:43827".parse().unwrap());
        h.insert("authorization", "Bearer secret".parse().unwrap());
        h.insert("origin", "https://evil.test".parse().unwrap());
        assert!(!authorized(&h, "secret"));
        h.insert("origin", "chrome-extension://abc".parse().unwrap());
        assert!(authorized(&h, "secret"));
        assert!(!authorized(&h, "other"));
        h.insert("host", "evil.test:43827".parse().unwrap());
        assert!(!authorized(&h, "secret"));
    }
    #[test]
    fn stale_browser_data_is_discarded() {
        let b = Bridge {
            enabled: true,
            sample: Some((
                Instant::now() - Duration::from_secs(10),
                BrowserContext::default(),
            )),
            ..Bridge::default()
        };
        assert!(b.sample().is_none());
    }
}
