//! Optional Spotify Web API adapter. OAuth tokens never cross frontend IPC.
use crate::{model::*, platform::Platform};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use reqwest::blocking::{Client, Response};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    io::{Read, Write},
    net::TcpListener,
    sync::{
        atomic::{AtomicU64, Ordering},
        Mutex,
    },
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use subtle::ConstantTimeEq;

pub const REDIRECT: &str = "http://127.0.0.1:43828/callback";
static REVISION: AtomicU64 = AtomicU64::new(0);
static AUTH_LOCK: Mutex<()> = Mutex::new(());
#[derive(Serialize, Deserialize)]
struct Tokens {
    access: String,
    refresh: String,
    expires: u64,
}
#[derive(Deserialize)]
struct TokenResponse {
    access_token: String,
    refresh_token: Option<String>,
    expires_in: u64,
}
fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}
fn network(_: reqwest::Error) -> Error {
    err("Spotify ağına bağlanılamadı veya yanıt geçersiz; bağlantınızı kontrol edin")
}
fn client() -> Result<Client> {
    Client::builder()
        .timeout(Duration::from_secs(6))
        .connect_timeout(Duration::from_secs(3))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .map_err(network)
}
fn entry(id: &str) -> Result<keyring::Entry> {
    keyring::Entry::new("dev.musicoptimizer.spotify", id)
        .map_err(|e| err(format!("Güvenli kimlik deposu: {e}")))
}
fn store(id: &str, tokens: &Tokens) -> Result<()> {
    entry(id)?
        .set_password(&serde_json::to_string(tokens)?)
        .map_err(|e| err(format!("Kimlik bilgisi saklanamadı: {e}")))
}
fn check_client_id(id: &str) -> Result<()> {
    if id.len() == 32 && id.bytes().all(|b| b.is_ascii_hexdigit()) {
        Ok(())
    } else {
        Err(err("Spotify Client ID geçersiz"))
    }
}

fn token_response(response: Response, previous: Option<String>) -> Result<Tokens> {
    if !response.status().is_success() {
        return Err(err(format!(
            "Spotify yetkilendirmesi başarısız (HTTP {}). Yeniden bağlanın.",
            response.status().as_u16()
        )));
    }
    let result: TokenResponse = response.json().map_err(network)?;
    Ok(Tokens {
        access: result.access_token,
        refresh: result
            .refresh_token
            .or(previous)
            .ok_or_else(|| err("Spotify yenileme anahtarı dönmedi"))?,
        expires: now() + result.expires_in,
    })
}

/// Run on a dedicated blocking task, independently of the media worker.
pub fn login(id: &str) -> Result<()> {
    check_client_id(id)?;
    let listener = TcpListener::bind((std::net::Ipv4Addr::LOCALHOST, 43828))?;
    listener.set_nonblocking(true)?;
    let verifier = format!(
        "{}{}",
        uuid::Uuid::new_v4().simple(),
        uuid::Uuid::new_v4().simple()
    );
    let state = uuid::Uuid::new_v4().simple().to_string();
    let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
    let mut authorize = url::Url::parse("https://accounts.spotify.com/authorize")
        .map_err(|_| err("OAuth adresi geçersiz"))?;
    authorize.query_pairs_mut().extend_pairs([
        ("client_id", id),
        ("response_type", "code"),
        ("redirect_uri", REDIRECT),
        ("code_challenge_method", "S256"),
        ("code_challenge", &challenge),
        ("state", &state),
        (
            "scope",
            "user-read-playback-state user-modify-playback-state",
        ),
    ]);
    open_browser(authorize.as_str())?;
    let deadline = Instant::now() + Duration::from_secs(120);
    let code = loop {
        if Instant::now() >= deadline {
            return Err(err("Spotify bağlantısı 2 dakika içinde tamamlanmadı"));
        }
        match listener.accept() {
            Ok((mut stream, peer)) => {
                if !peer.ip().is_loopback() {
                    continue;
                }
                stream.set_read_timeout(Some(Duration::from_secs(2)))?;
                stream.set_write_timeout(Some(Duration::from_secs(2)))?;
                let mut buffer = [0u8; 8192];
                let mut size = 0;
                while size < buffer.len() {
                    match stream.read(&mut buffer[size..]) {
                        Ok(0) | Err(_) => break,
                        Ok(n) => size += n,
                    }
                    if buffer[..size].windows(4).any(|w| w == b"\r\n\r\n") {
                        break;
                    }
                }
                let request = String::from_utf8_lossy(&buffer[..size]);
                let target = request
                    .lines()
                    .next()
                    .and_then(|line| line.strip_prefix("GET "))
                    .and_then(|s| s.split(' ').next());
                let parsed = target.and_then(|target| {
                    url::Url::parse(&format!("http://127.0.0.1:43828{target}")).ok()
                });
                let outcome = parsed.and_then(|u| {
                    if u.path() != "/callback" {
                        return None;
                    }
                    let params: std::collections::HashMap<_, _> =
                        u.query_pairs().into_owned().collect();
                    if !bool::from(params.get("state")?.as_bytes().ct_eq(state.as_bytes())) {
                        return None;
                    }
                    if params.contains_key("error") {
                        Some(Err(err("Spotify erişimi kullanıcı tarafından reddedildi")))
                    } else {
                        params.get("code").cloned().map(Ok)
                    }
                });
                let (status, body) = if outcome.is_some() {
                    ("200 OK", "Spotify authorization received. You can close this tab and return to Deskody.")
                } else {
                    ("400 Bad Request", "Invalid authorization callback.")
                };
                let _ = write!(stream, "HTTP/1.1 {status}\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n{body}", body.len());
                if let Some(outcome) = outcome {
                    break outcome?;
                }
            }
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                std::thread::sleep(Duration::from_millis(50))
            }
            Err(e) => return Err(e.into()),
        }
    };
    let response = client()?
        .post("https://accounts.spotify.com/api/token")
        .form(&[
            ("grant_type", "authorization_code"),
            ("client_id", id),
            ("code", &code),
            ("redirect_uri", REDIRECT),
            ("code_verifier", &verifier),
        ])
        .send()
        .map_err(network)?;
    let tokens = token_response(response, None)?;
    let _guard = AUTH_LOCK
        .lock()
        .map_err(|_| err("Spotify kimlik kilit hatası"))?;
    store(id, &tokens)?;
    REVISION.fetch_add(1, Ordering::Relaxed);
    Ok(())
}
pub fn logout(id: &str) -> Result<()> {
    let _guard = AUTH_LOCK
        .lock()
        .map_err(|_| err("Spotify kimlik kilit hatası"))?;
    check_client_id(id)?;
    match entry(id)?.delete_credential() {
        Ok(()) | Err(keyring::Error::NoEntry) => (),
        Err(e) => return Err(err(format!("Bağlantı silinemedi: {e}"))),
    }
    REVISION.fetch_add(1, Ordering::Relaxed);
    Ok(())
}
pub fn open_browser(url: &str) -> Result<()> {
    #[cfg(target_os = "macos")]
    {
        crate::process::run("/usr/bin/open", &[url], Duration::from_secs(3))?;
    }
    #[cfg(target_os = "linux")]
    {
        crate::process::run("xdg-open", &[url], Duration::from_secs(3))?;
    }
    #[cfg(target_os = "windows")]
    {
        let uri = ::windows::Foundation::Uri::CreateUri(&::windows::core::HSTRING::from(url))
            .map_err(|_| err("Tarayıcı bağlantısı açılamadı"))?;
        if !::windows::System::Launcher::LaunchUriAsync(&uri)
            .map_err(|_| err("Tarayıcı açılamadı"))?
            .get()
            .map_err(|_| err("Tarayıcı açılamadı"))?
        {
            return Err(err("Tarayıcı açılamadı"));
        }
    }
    Ok(())
}

pub struct WithSpotify {
    pub native: Box<dyn Platform>,
    web: WebApi,
}
struct WebApi {
    client: Option<Client>,
    tokens: Option<Tokens>,
    client_id: String,
    revision: u64,
    retry_after: Instant,
    cached: Option<(Instant, Vec<Player>)>,
}
impl WebApi {
    fn new() -> Self {
        Self {
            client: None,
            tokens: None,
            client_id: String::new(),
            revision: 0,
            retry_after: Instant::now(),
            cached: None,
        }
    }
    fn token(&mut self) -> Result<String> {
        let _guard = AUTH_LOCK
            .lock()
            .map_err(|_| err("Spotify kimlik kilit hatası"))?;
        if self.revision != REVISION.load(Ordering::Relaxed) {
            self.tokens = None;
            self.cached = None;
            self.revision = REVISION.load(Ordering::Relaxed);
        }
        if self.client.is_none() {
            self.client = Some(client()?);
        }
        if self.tokens.is_none() {
            self.tokens = Some(serde_json::from_str(
                &entry(&self.client_id)?.get_password().map_err(|_| {
                    err("Önce Ayarlar → Spotify hesabını bağla seçeneğini kullanın")
                })?,
            )?);
        }
        let tokens = self
            .tokens
            .as_ref()
            .ok_or_else(|| err("Spotify bağlantısı yok"))?;
        if tokens.expires <= now() + 60 {
            let refresh = tokens.refresh.clone();
            let response = self
                .client
                .as_ref()
                .ok_or_else(|| err("HTTP istemcisi yok"))?
                .post("https://accounts.spotify.com/api/token")
                .form(&[
                    ("grant_type", "refresh_token"),
                    ("refresh_token", &refresh),
                    ("client_id", &self.client_id),
                ])
                .send()
                .map_err(network)?;
            let tokens = token_response(response, Some(refresh))?;
            store(&self.client_id, &tokens)?;
            // A second client (search or playback) must pick up a rotated refresh token.
            self.revision = REVISION.fetch_add(1, Ordering::Relaxed) + 1;
            self.tokens = Some(tokens);
        }
        Ok(self
            .tokens
            .as_ref()
            .ok_or_else(|| err("Spotify bağlantısı yok"))?
            .access
            .clone())
    }
    fn request(
        &mut self,
        method: reqwest::Method,
        path: &str,
        body: Option<serde_json::Value>,
    ) -> Result<Option<serde_json::Value>> {
        if Instant::now() < self.retry_after {
            return Err(err(
                "Spotify istek sınırı: yeniden denemeden önce bekleniyor",
            ));
        }
        let token = self.token()?;
        let reading = method == reqwest::Method::GET;
        let mut request = self
            .client
            .as_ref()
            .ok_or_else(|| err("HTTP istemcisi yok"))?
            .request(method, format!("https://api.spotify.com/v1/{path}"))
            .bearer_auth(token);
        if let Some(body) = body {
            request = request.json(&body);
        }
        let response = request.send().map_err(network)?;
        let code = response.status().as_u16();
        if code == 429 {
            let delay = response
                .headers()
                .get("retry-after")
                .and_then(|h| h.to_str().ok())
                .and_then(|v| v.parse::<u64>().ok())
                .unwrap_or(30)
                .clamp(1, 3600);
            self.retry_after = Instant::now() + Duration::from_secs(delay);
            return Err(err(format!(
                "Spotify istek sınırı; {delay} saniye beklenecek"
            )));
        }
        if code == 401 {
            if let Some(t) = &mut self.tokens {
                t.expires = 0;
            }
            return Err(err("Spotify oturumu yenilenmeli; tekrar deneniyor"));
        }
        if code == 403 {
            return Err(err("Spotify bu işlemi reddetti. Premium üyeliğinizi ve Developer uygulama erişimini kontrol edin."));
        }
        if code == 404 {
            return Err(err(
                "Spotify cihazı aktif değil; seçili cihazda bir parça açın",
            ));
        }
        if !response.status().is_success() {
            return Err(err(format!("Spotify HTTP {code}")));
        }
        // Player commands answer with 200 or 204 and no body worth reading.
        if code == 204 || !reading {
            Ok(None)
        } else {
            serde_json::from_reader(std::io::BufReader::new(response.take(2 * 1024 * 1024)))
                .map(Some)
                .map_err(|_| err("Spotify ağına bağlanılamadı veya yanıt geçersiz; bağlantınızı kontrol edin"))
        }
    }
    fn web_players(&mut self, settings: &Settings) -> Result<Vec<Player>> {
        if self.client_id != settings.spotify_client_id {
            self.tokens = None;
            self.cached = None;
            self.client_id = settings.spotify_client_id.clone();
        }
        if self.revision == REVISION.load(Ordering::Relaxed) {
            if let Some((at, p)) = &self.cached {
                if at.elapsed() < Duration::from_secs(3) {
                    return Ok(p.clone());
                }
            }
        }
        let devices = self
            .request(reqwest::Method::GET, "me/player/devices", None)?
            .unwrap_or_default();
        let state = self
            .request(reqwest::Method::GET, "me/player", None)?
            .unwrap_or_default();
        let active = state["device"]["id"].as_str().unwrap_or("");
        let denied = |action: &str| state["actions"]["disallows"][action].as_bool() == Some(true);
        let mut players = vec![];
        for d in devices["devices"].as_array().into_iter().flatten() {
            let Some(id) = d["id"].as_str() else {
                continue;
            };
            let current = id == active;
            let restricted = d["is_restricted"].as_bool().unwrap_or(true);
            let settable = current && !restricted;
            players.push(Player {
                display_duration: None,
                id: format!("spotify:web:{id}"),
                name: format!("Spotify · {}", d["name"].as_str().unwrap_or("Cihaz")),
                playing: Some(current && state["is_playing"].as_bool().unwrap_or(false)),
                volume: if d["supports_volume"].as_bool() == Some(false) {
                    None
                } else {
                    d["volume_percent"].as_f64().map(|v| v / 100.0)
                },
                track: if current {
                    state["item"]["name"].as_str().unwrap_or("").into()
                } else {
                    String::new()
                },
                artist: if current {
                    state["item"]["artists"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .filter_map(|a| a["name"].as_str())
                        .collect::<Vec<_>>()
                        .join(", ")
                } else {
                    String::new()
                },
                can_play: !restricted,
                can_pause: !restricted,
                can_open_uri: !restricted,
                track_id: if current {
                    state["item"]["uri"].as_str().unwrap_or("").into()
                } else {
                    String::new()
                },
                artwork: if current {
                    state["item"]["album"]["images"][0]["url"]
                        .as_str()
                        .or_else(|| state["item"]["images"][0]["url"].as_str())
                        .map(str::to_owned)
                } else {
                    None
                },
                duration: if current {
                    state["item"]["duration_ms"].as_f64().map(|v| v / 1000.0)
                } else {
                    None
                },
                position: if current {
                    state["progress_ms"].as_f64().map(|v| v / 1000.0)
                } else {
                    None
                },
                sampled_at: Some(timestamp()),
                can_seek: current
                    && !restricted
                    && state["actions"]["disallows"]["seeking"].as_bool() != Some(true),
                can_next: current
                    && !restricted
                    && state["actions"]["disallows"]["skipping_next"].as_bool() != Some(true),
                can_previous: current
                    && !restricted
                    && state["actions"]["disallows"]["skipping_prev"].as_bool() != Some(true),
                can_queue: current && !restricted,
                can_save: false,
                // Reading or changing likes needs scopes this connection does not ask for.
                liked: None,
                shuffle: state["shuffle_state"]
                    .as_bool()
                    .filter(|_| settable && !denied("toggling_shuffle")),
                repeat: match state["repeat_state"].as_str() {
                    _ if !settable || denied("toggling_repeat_context") => None,
                    Some("off") => Some(Repeat::Off),
                    Some("context") => Some(Repeat::All),
                    Some("track") => Some(Repeat::One),
                    _ => None,
                },
                can_repeat_one: !denied("toggling_repeat_track"),
            });
        }
        self.cached = Some((Instant::now(), players.clone()));
        Ok(players)
    }
}

// Independent of the automation worker and its player cache. Keep Retry-After
// across searches without keeping another copy of credentials between requests.
pub fn search(id: &str, query: &str, kind: &str) -> Result<serde_json::Value> {
    static RETRY: Mutex<Option<Instant>> = Mutex::new(None);
    check_client_id(id)?;
    let mut web = WebApi::new();
    web.client_id = id.into();
    let params = url::form_urlencoded::Serializer::new(String::new())
        .extend_pairs([("type", kind), ("limit", "8"), ("q", query)])
        .finish();
    if let Some(until) = *RETRY
        .lock()
        .map_err(|_| err("Şarkı araması tamamlanamadı."))?
    {
        web.retry_after = until;
    }
    let result = web.request(reqwest::Method::GET, &format!("search?{params}"), None);
    if web.retry_after > Instant::now() {
        let mut retry = RETRY
            .lock()
            .map_err(|_| err("Şarkı araması tamamlanamadı."))?;
        *retry = (*retry).max(Some(web.retry_after));
    }
    result?.ok_or_else(|| err("Şarkı araması tamamlanamadı."))
}

impl WithSpotify {
    pub fn new(native: Box<dyn Platform>) -> Self {
        Self {
            native,
            web: WebApi::new(),
        }
    }
    fn device(player: &str) -> Result<&str> {
        player
            .strip_prefix("spotify:web:")
            .filter(|s| {
                !s.is_empty()
                    && s.len() <= 128
                    && s.bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
            })
            .ok_or_else(|| err("Spotify cihaz kimliği geçersiz"))
    }
}
impl Platform for WithSpotify {
    fn context(&mut self, settings: &Settings) -> Result<Context> {
        self.native.context(settings)
    }
    fn permissions(&self) -> Permissions {
        self.native.permissions()
    }
    fn request_permission(&self, kind: &str) -> Result<()> {
        self.native.request_permission(kind)
    }
    fn players(&mut self, settings: &Settings) -> Result<Vec<Player>> {
        if settings.provider != Provider::Spotify || !settings.spotify_web {
            return self.native.players(settings);
        }
        let mut players = self.web.web_players(settings)?;
        players.extend(
            self.native
                .players(settings)
                .unwrap_or_default()
                .into_iter()
                .filter(|p| !p.id.to_lowercase().contains("spotify")),
        );
        Ok(players)
    }
    fn play(&mut self, player: &str, uri: Option<&str>) -> Result<()> {
        if !player.starts_with("spotify:web:") {
            return self.native.play(player, uri);
        }
        let id = Self::device(player)?;
        let body = playback_body(uri)?;
        self.web.request(
            reqwest::Method::PUT,
            &format!("me/player/play?device_id={id}"),
            body,
        )?;
        self.web.cached = None;
        Ok(())
    }
    fn pause(&mut self, player: &str) -> Result<()> {
        if !player.starts_with("spotify:web:") {
            return self.native.pause(player);
        }
        self.web.request(
            reqwest::Method::PUT,
            &format!("me/player/pause?device_id={}", Self::device(player)?),
            None,
        )?;
        self.web.cached = None;
        Ok(())
    }
    fn volume(&mut self, player: &str, value: f64) -> Result<()> {
        if !player.starts_with("spotify:web:") {
            return self.native.volume(player, value);
        }
        self.web.request(
            reqwest::Method::PUT,
            &format!(
                "me/player/volume?device_id={}&volume_percent={}",
                Self::device(player)?,
                (value.clamp(0.0, 1.0) * 100.0).round() as u8
            ),
            None,
        )?;
        self.web.cached = None;
        Ok(())
    }
    fn transport(&mut self, player: &str, action: &TransportAction) -> Result<()> {
        if !player.starts_with("spotify:web:") {
            return self.native.transport(player, action);
        }
        let id = Self::device(player)?;
        let (method, path) = match action {
            TransportAction::Next => (
                reqwest::Method::POST,
                format!("me/player/next?device_id={id}"),
            ),
            TransportAction::Previous => (
                reqwest::Method::POST,
                format!("me/player/previous?device_id={id}"),
            ),
            TransportAction::Seek { position, track_id } => {
                let state = self
                    .web
                    .request(reqwest::Method::GET, "me/player", None)?
                    .unwrap_or_default();
                if state["item"]["uri"].as_str() != Some(track_id)
                    || state["device"]["id"].as_str() != Some(id)
                {
                    return Err(err("Parça değişti; tekrar deneyin"));
                }
                (
                    reqwest::Method::PUT,
                    format!(
                        "me/player/seek?device_id={id}&position_ms={}",
                        (position * 1000.0) as u64
                    ),
                )
            }
            TransportAction::Shuffle { on } => (
                reqwest::Method::PUT,
                format!("me/player/shuffle?device_id={id}&state={on}"),
            ),
            TransportAction::Repeat { mode } => (
                reqwest::Method::PUT,
                format!(
                    "me/player/repeat?device_id={id}&state={}",
                    match mode {
                        Repeat::Off => "off",
                        Repeat::All => "context",
                        Repeat::One => "track",
                    }
                ),
            ),
        };
        self.web.request(method, &path, None)?;
        self.web.cached = None;
        Ok(())
    }
    fn queue(&mut self, player: &str, uri: &str) -> Result<()> {
        if !player.starts_with("spotify:web:") {
            return self.native.queue(player, uri);
        }
        let uri = crate::config::spotify_uri(uri)?;
        if !uri.starts_with("spotify:track:") {
            return Err(err("Spotify’da bu işlem yalnızca şarkılarla yapılabilir."));
        }
        self.web.request(
            reqwest::Method::POST,
            &format!(
                "me/player/queue?device_id={}&uri={uri}",
                Self::device(player)?
            ),
            None,
        )?;
        Ok(())
    }
    fn liked(&mut self, player: &Player) -> Option<bool> {
        if player.id.starts_with("spotify:web:") {
            return None;
        }
        self.native.liked(player)
    }
    fn set_liked(&mut self, player: &str, track_id: &str, liked: bool) -> Result<()> {
        if player.starts_with("spotify:web:") {
            return Err(err("Bu oynatıcıda beğenme desteklenmiyor"));
        }
        self.native.set_liked(player, track_id, liked)
    }
    // Changing playlists needs scopes this connection does not ask for, so
    // `can_save` stays false for its players and the native ones answer here.
    fn playlists(&mut self, player: &str, track_id: &str) -> Result<Vec<Playlist>> {
        self.native.playlists(player, track_id)
    }
    fn save(&mut self, player: &str, track_id: &str, playlist: &str) -> Result<()> {
        self.native.save(player, track_id, playlist)
    }
    // Reading the library needs a scope this connection does not ask for.
    fn collection(&mut self, player: &str) -> Result<Vec<SavedMusic>> {
        self.native.collection(player)
    }
    fn suggestions(&mut self, player: &str, more: bool) -> Result<Vec<SavedMusic>> {
        self.native.suggestions(player, more)
    }
    fn upcoming(&mut self, player: &str) -> Result<Vec<SavedMusic>> {
        self.native.upcoming(player)
    }
    fn edit_queue(&mut self, player: &str, entry: &str, edit: &QueueEdit) -> Result<()> {
        self.native.edit_queue(player, entry, edit)
    }
    fn lyrics(&mut self, player: &str, track_id: &str) -> Result<Lyrics> {
        self.native.lyrics(player, track_id)
    }
    fn media_key(&mut self) -> Result<()> {
        self.native.media_key()
    }
}

// Spotify accepts individual tracks under `uris`; contexts are only for
// playlists/albums (and artists, which Deskody does not accept as rule targets).
fn playback_body(input: Option<&str>) -> Result<Option<serde_json::Value>> {
    input
        .map(|input| {
            let uri = crate::config::spotify_uri(input)?;
            Ok(if uri.starts_with("spotify:track:") {
                serde_json::json!({"uris": [uri]})
            } else {
                serde_json::json!({"context_uri": uri})
            })
        })
        .transpose()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn playback_request_distinguishes_tracks_contexts_and_resume() {
        assert_eq!(playback_body(None).unwrap(), None);
        assert_eq!(
            playback_body(Some(
                "https://open.spotify.com/track/4LhgwcTWwJQc6DFTkLXVEc?si=074c6afa0721455b"
            ))
            .unwrap(),
            Some(serde_json::json!({"uris":["spotify:track:4LhgwcTWwJQc6DFTkLXVEc"]}))
        );
        for kind in ["playlist", "album"] {
            let uri = format!("spotify:{kind}:37i9dQZF1EIWSf6WayhJZ9");
            assert_eq!(
                playback_body(Some(&uri)).unwrap(),
                Some(serde_json::json!({"context_uri":uri}))
            );
        }
        assert!(playback_body(Some("spotify:artist:37i9dQZF1EIWSf6WayhJZ9")).is_err());
    }
    #[test]
    fn pkce_matches_rfc7636_vector() {
        assert_eq!(
            URL_SAFE_NO_PAD.encode(Sha256::digest(
                b"dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
            )),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        );
    }
    #[test]
    fn rejects_query_injection_in_device_id() {
        assert!(WithSpotify::device("spotify:web:abc&device_id=evil").is_err());
        assert_eq!(WithSpotify::device("spotify:web:abc123").unwrap(), "abc123");
    }
}
