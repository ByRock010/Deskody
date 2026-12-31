use serde::{Deserialize, Serialize};

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{0}")]
    Message(String),
    #[error(transparent)]
    Io(#[from] std::io::Error),
    #[error(transparent)]
    Json(#[from] serde_json::Error),
}
pub type Result<T> = std::result::Result<T, Error>;
pub fn err(message: impl Into<String>) -> Error {
    Error::Message(message.into())
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Context {
    pub app: String,
    pub app_id: String,
    pub title: String,
    pub url: Option<String>,
    pub document: Option<String>,
    pub is_browser: bool,
    /// None means the platform cannot determine other audio, never "silent".
    pub other_audio: Option<bool>,
    /// Browser audio is separate so the Bridge can exclude its selected music tab.
    pub browser_audio: Option<bool>,
    #[serde(default)]
    pub call_audio: bool,
    #[serde(default)]
    pub screen_locked: bool,
    pub source: String,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Provider {
    Spotify,
    System,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct InstalledApplication {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub aliases: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "kind", content = "value", rename_all = "camelCase")]
pub enum Matcher {
    App(String),
    Apps(Vec<InstalledApplication>),
    Domain(String),
    Title(String),
    FileExtension(String),
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum Action {
    Pause,
    Play {
        playlist: Option<String>,
        /// Display only. Playback and rule decisions always use the validated target.
        #[serde(
            default,
            rename = "trackLabel",
            skip_serializing_if = "Option::is_none"
        )]
        track_label: Option<String>,
    },
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Rule {
    pub id: String,
    pub name: String,
    pub enabled: bool,
    pub priority: i32,
    pub matcher: Matcher,
    pub action: Action,
}

#[derive(Clone, Copy, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Language {
    #[default]
    En,
    Tr,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum NotchBrowser {
    Chrome,
    Brave,
    Edge,
    Firefox,
    Chromium,
    Arc,
    Vivaldi,
    Opera,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Settings {
    #[serde(default)]
    pub language: Language,
    #[serde(default = "default_notch_enabled")]
    pub notch_enabled: bool,
    #[serde(default = "default_notch_enabled")]
    pub notch_now_playing: bool,
    #[serde(default)]
    pub notch_live_audio: bool,
    #[serde(default)]
    pub notch_browser: Option<NotchBrowser>,
    #[serde(default = "default_notch_enabled")]
    pub notch_fullscreen: bool,
    /// False only while a first installation has not finished or skipped the introduction.
    #[serde(default = "default_onboarding_done")]
    pub onboarding_done: bool,
    pub version: u32,
    pub enabled: bool,
    pub provider: Provider,
    #[serde(default)]
    pub spotify_web: bool,
    #[serde(default)]
    pub spotify_client_id: String,
    /// Exact GSMTC source ID / MPRIS bus name. Never control an arbitrary session.
    pub target_player: String,
    pub poll_ms: u64,
    pub settle_ms: u64,
    pub fade_ms: u64,
    pub pause_on_other_audio: bool,
    #[serde(default)]
    pub pause_on_lock: bool,
    #[serde(default, rename = "mediaProtectionOnly", skip_serializing)]
    pub(crate) retired_media_protection_only: bool,
    pub browser_bridge: bool,
    pub rules: Vec<Rule>,
}

fn default_notch_enabled() -> bool {
    true
}
/// Settings written before the introduction existed belong to an existing user.
fn default_onboarding_done() -> bool {
    true
}

impl Settings {
    /// The explicit system-session picker can also select Spotify.
    pub fn targets_spotify(&self) -> bool {
        self.provider == Provider::Spotify || is_spotify_id(&self.target_player)
    }
}

pub fn is_spotify_id(id: &str) -> bool {
    let id = id.to_ascii_lowercase();
    matches!(
        id.as_str(),
        "com.spotify.client" | "spotify" | "spotify.exe"
    ) || id.starts_with("spotify:web:")
        || id.starts_with("spotifyab.spotifymusic_")
        || id == "org.mpris.mediaplayer2.spotify"
        || id.starts_with("org.mpris.mediaplayer2.spotify.")
}

impl Default for Settings {
    fn default() -> Self {
        let mut rules = Vec::new();
        for (name, app) in [
            ("Coding · VS Code", "Visual Studio Code"),
            ("Coding · Terminal", "Terminal"),
            ("Coding · Xcode", "Xcode"),
            ("Coding · Windows Terminal", "WindowsTerminal"),
            ("Coding · Linux", "code"),
        ] {
            rules.push(Rule {
                id: uuid::Uuid::new_v4().to_string(),
                name: name.into(),
                enabled: true,
                priority: 50,
                matcher: Matcher::App(app.into()),
                action: Action::Play {
                    playlist: None,
                    track_label: None,
                },
            });
        }
        rules.push(Rule {
            id: uuid::Uuid::new_v4().to_string(),
            name: "Study".into(),
            enabled: true,
            priority: 60,
            matcher: Matcher::FileExtension("pdf".into()),
            action: Action::Play {
                playlist: None,
                track_label: None,
            },
        });
        Self {
            version: 1,
            language: Language::En,
            notch_enabled: true,
            notch_now_playing: true,
            notch_live_audio: false,
            notch_browser: None,
            notch_fullscreen: true,
            onboarding_done: false,
            enabled: false,
            provider: Provider::Spotify,
            spotify_web: false,
            spotify_client_id: String::new(),
            target_player: String::new(),
            poll_ms: 1500,
            settle_ms: 2000,
            fade_ms: 600,
            pause_on_other_audio: true,
            pause_on_lock: false,
            retired_media_protection_only: false,
            browser_bridge: false,
            rules,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Capability {
    pub name: String,
    pub available: bool,
    pub detail: String,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Permissions {
    pub accessibility: bool,
    pub automation: String,
    pub platform: String,
    pub capabilities: Vec<Capability>,
    /// Consents the introduction can ask for one at a time (macOS, only while it is open).
    #[serde(default)]
    pub grants: Vec<Grant>,
}

#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Consent {
    Undetermined,
    Granted,
    Denied,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Grant {
    /// `spotify`, `browser` or `audio`; also the `request_permission` kind.
    pub kind: String,
    /// Application the consent is about; empty for audio.
    pub name: String,
    pub state: Consent,
}

/// The YouTube Music tab that the browser extension reports.
pub const YOUTUBE_MUSIC: &str = "browser:music.youtube.com";
#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
#[serde(default)]
pub struct Player {
    pub id: String,
    pub name: String,
    pub playing: Option<bool>,
    pub volume: Option<f64>,
    pub track: String,
    pub artist: String,
    pub can_play: bool,
    pub can_pause: bool,
    pub can_open_uri: bool,
    pub track_id: String,
    pub artwork: Option<String>,
    pub duration: Option<f64>,
    /// Provider UI's total-time label; presentation only, never a seek bound.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub display_duration: Option<f64>,
    pub position: Option<f64>,
    pub sampled_at: Option<f64>,
    pub can_seek: bool,
    pub can_next: bool,
    pub can_previous: bool,
    /// Whether music can be added after the current track.
    pub can_queue: bool,
    /// Whether the current track can be added to one of the user's playlists.
    pub can_save: bool,
    /// Whether the current track is liked; absent when the player cannot tell.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub liked: Option<bool>,
    /// Absent when the player cannot tell or change it, like `repeat`.
    #[serde(skip_serializing_if = "Option::is_none")]
    pub shuffle: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub repeat: Option<Repeat>,
    /// Whether the player also reports repeating a single song.
    pub can_repeat_one: bool,
}
impl Player {
    /// Whether the songs after the current one can be read.
    pub fn has_upcoming(&self) -> bool {
        self.can_queue && !self.id.starts_with("spotify:web:")
    }
    /// Whether the service suggests songs, also before anything plays.
    pub fn has_suggestions(&self) -> bool {
        self.can_open_uri && [YOUTUBE_MUSIC, "com.spotify.client"].contains(&&*self.id)
    }
    /// Only YouTube Music's own page offers the words of a song.
    pub fn has_lyrics(&self) -> bool {
        self.id == YOUTUBE_MUSIC && !self.track_id.is_empty()
    }
}
#[derive(Clone, Copy, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Repeat {
    Off,
    /// The whole playlist, album or queue.
    All,
    One,
}

/// Something the user can start again: a search result or the current track.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct MusicItem {
    pub kind: crate::search::Kind,
    pub title: String,
    pub artist: String,
    pub url: String,
}
impl MusicItem {
    /// Bounded text and a canonical, playable target.
    pub fn checked(self) -> Result<Self> {
        let text = |value: String| {
            value
                .chars()
                .map(|c| if c.is_control() { ' ' } else { c })
                .take(200)
                .collect::<String>()
                .trim()
                .to_owned()
        };
        Ok(Self {
            kind: self.kind,
            title: text(self.title),
            artist: text(self.artist),
            url: crate::config::media_uri(&self.url)?,
        })
    }
    /// The track a player reports, when it has a link Deskody can start again.
    pub fn playing(player: &Player) -> Option<Self> {
        let url = if player.id == "browser:music.youtube.com" {
            format!("https://music.youtube.com/watch?v={}", player.track_id)
        } else {
            player.track_id.clone()
        };
        Self {
            kind: crate::search::Kind::Track,
            title: player.track.clone(),
            artist: player.artist.clone(),
            url,
        }
        .checked()
        .ok()
    }
    /// The same form the rule editor gives a chosen song.
    pub fn label(&self) -> String {
        [self.title.as_str(), self.artist.as_str()]
            .into_iter()
            .filter(|part| !part.is_empty())
            .collect::<Vec<_>>()
            .join(" · ")
    }
}

/// The music "always play this here" would use.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Keep {
    pub music: MusicItem,
    /// The active rule already plays it.
    pub kept: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackActivity {
    pub app: String,
    pub reason: String,
    pub rule_name: bool,
    pub player: String,
    pub action: String,
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct Activity {
    pub time: u64,
    pub message: String,
    pub level: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub playback: Option<PlaybackActivity>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Status {
    pub enabled: bool,
    pub context: Context,
    pub last_context: Option<Context>,
    pub player: Option<Player>,
    pub decision: String,
    pub active_rule: Option<String>,
    pub error: Option<String>,
    pub manual_override: bool,
    #[serde(default)]
    pub media_interrupted: bool,
    pub bridge_connected: bool,
    pub activity: Vec<Activity>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub keep: Option<Keep>,
}

/// Seconds at every IPC/adapter boundary (native ticks are converted in adapters).
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase", deny_unknown_fields)]
pub enum TransportAction {
    Next,
    Previous,
    Seek {
        position: f64,
        #[serde(rename = "trackId")]
        track_id: String,
    },
    Shuffle {
        on: bool,
    },
    Repeat {
        mode: Repeat,
    },
}
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct TransportRequest {
    pub player_id: String,
    pub action: TransportAction,
}
pub fn timestamp() -> f64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f64()
}
impl Player {
    pub fn normalize_timeline(&mut self) {
        self.duration = self
            .duration
            .filter(|v| v.is_finite() && *v > 0.0 && *v <= 604800.0);
        self.display_duration = self.display_duration.filter(|v| {
            v.is_finite() && *v > 0.0 && self.duration.is_some_and(|d| (d - *v).abs() <= 3.0)
        });
        self.position = self
            .position
            .filter(|v| v.is_finite() && *v >= 0.0)
            .map(|v| v.min(self.duration.unwrap_or(v)));
        self.sampled_at = self
            .sampled_at
            .filter(|v| v.is_finite() && *v > 0.0 && *v <= timestamp() + 5.0)
            .or(Some(timestamp()));
        self.can_seek &=
            self.duration.is_some() && self.position.is_some() && !self.track_id.is_empty();
    }
}
/// Like or unlike the track the user saw.
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct LikeRequest {
    pub player_id: String,
    pub track_id: String,
    pub liked: bool,
}
impl LikeRequest {
    pub fn validate(&self, player: &Player) -> Result<()> {
        if self.player_id != player.id {
            return Err(err("Seçili oynatıcı değişti; tekrar deneyin"));
        }
        if self.track_id.is_empty() || self.track_id != player.track_id {
            return Err(err("Parça değişti; tekrar deneyin"));
        }
        Ok(())
    }
}
/// A playlist the user can add songs to.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Playlist {
    pub id: String,
    pub title: String,
    /// The song is already in it, as far as the player tells.
    #[serde(default)]
    pub saved: bool,
}
/// A playlist or album in the user's library at their music service.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct SavedMusic {
    pub kind: crate::search::Kind,
    pub title: String,
    pub artist: String,
    /// Shown only, such as the number of songs. Never remembered with the music.
    #[serde(default)]
    pub detail: String,
    pub url: String,
    #[serde(default, skip_serializing)]
    pub cover: Option<String>,
    /// The player's own name for a place in its queue; empty when it cannot be changed.
    /// The same song can have several.
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub entry: String,
}
impl SavedMusic {
    /// A playlist or album of the library.
    pub fn checked(self) -> Option<Self> {
        use crate::search::Kind;
        self.checked_as(&[Kind::Playlist, Kind::Album])
    }
    /// A song that plays later.
    pub fn checked_song(self) -> Option<Self> {
        self.checked_as(&[crate::search::Kind::Track])
    }
    /// Bounded text, a playable target and a cover from a known host.
    fn checked_as(self, kinds: &[crate::search::Kind]) -> Option<Self> {
        let detail = self.detail.chars().filter(|c| !c.is_control());
        let detail = detail.take(200).collect();
        let cover = self.cover.filter(|url| crate::artwork::allowed_url(url));
        let item = MusicItem {
            kind: self.kind,
            title: self.title,
            artist: self.artist,
            url: self.url,
        }
        .checked()
        .ok()?;
        let entry = Some(self.entry).filter(|entry| valid_entry(entry));
        (kinds.contains(&item.kind) && !item.title.is_empty()).then_some(Self {
            kind: item.kind,
            title: item.title,
            artist: item.artist,
            detail,
            url: item.url,
            cover,
            entry: entry.unwrap_or_default(),
        })
    }
}
fn valid_entry(entry: &str) -> bool {
    (1..=128).contains(&entry.len()) && entry.bytes().all(|b| b.is_ascii_graphic())
}
/// Changes one song after the current one, on the player the user is looking at.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct QueueEditRequest {
    pub player_id: String,
    /// `SavedMusic::entry` from the list the user saw.
    pub entry: String,
    pub edit: QueueEdit,
}
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "kind", rename_all = "camelCase", deny_unknown_fields)]
pub enum QueueEdit {
    /// Skip to it. The songs in between stay in the queue.
    Play,
    /// Place it after another entry, or right after the current song.
    Move {
        #[serde(default)]
        after: Option<String>,
    },
    Remove,
}
impl QueueEditRequest {
    pub fn checked(self) -> Result<Self> {
        let after = match &self.edit {
            QueueEdit::Move { after } => after.as_deref(),
            _ => None,
        };
        if !valid_entry(&self.entry)
            || after.is_some_and(|after| !valid_entry(after) || after == self.entry)
        {
            return Err(err("Geçersiz medya komutu"));
        }
        Ok(self)
    }
}
/// Empty text means that the service has none for the song.
#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Lyrics {
    pub text: String,
    /// Who provides them, in the service's own words.
    #[serde(default)]
    pub source: String,
}
impl Lyrics {
    pub fn checked(self) -> Self {
        let text = self.text.chars();
        let text = text.filter(|c| *c == '\n' || !c.is_control()).take(20_000);
        let source = self.source.chars().filter(|c| !c.is_control()).take(200);
        Self {
            text: text.collect::<String>().trim().to_owned(),
            source: source.collect::<String>().trim().to_owned(),
        }
    }
}
/// The track the user wanted to save. It may no longer be the current one.
#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct SaveRequest {
    pub player_id: String,
    pub track_id: String,
    pub playlist: String,
}
impl TransportRequest {
    pub fn validate(&self, player: &Player) -> Result<()> {
        if self.player_id != player.id {
            return Err(err("Seçili oynatıcı değişti; tekrar deneyin"));
        }
        match &self.action {
            TransportAction::Next if player.can_next => Ok(()),
            TransportAction::Previous if player.can_previous => Ok(()),
            TransportAction::Shuffle { .. } if player.shuffle.is_some() => Ok(()),
            TransportAction::Repeat { mode }
                if player.repeat.is_some() && (*mode != Repeat::One || player.can_repeat_one) =>
            {
                Ok(())
            }
            TransportAction::Seek { position, track_id } => {
                if !position.is_finite() || *position < 0.0 {
                    return Err(err("Geçersiz oynatma konumu"));
                }
                if track_id.is_empty() || *track_id != player.track_id {
                    return Err(err("Parça değişti; tekrar deneyin"));
                }
                if !player.can_seek
                    || !player
                        .duration
                        .is_some_and(|d| d.is_finite() && *position < d)
                {
                    return Err(err("Bu parçada konum değiştirme desteklenmiyor"));
                }
                Ok(())
            }
            _ => Err(err("Oynatıcı bu medya kontrolünü desteklemiyor")),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_players_that_can_answer_offer_the_queue_and_lyrics() {
        let offers = |id: &str, track_id: &str, can_queue: bool| {
            let player = Player {
                id: id.into(),
                track_id: track_id.into(),
                can_queue,
                ..Default::default()
            };
            (player.has_upcoming(), player.has_lyrics())
        };
        assert_eq!(offers(YOUTUBE_MUSIC, "a", true), (true, true));
        assert_eq!(offers(YOUTUBE_MUSIC, "", false), (false, false));
        assert_eq!(offers("com.spotify.client", "a", true), (true, false));
        // The Web API connection has no way to read them.
        assert_eq!(offers("spotify:web:abc", "a", true), (false, false));
        assert_eq!(offers("com.apple.Music", "a", false), (false, false));
    }
    #[test]
    fn suggestions_need_a_service_that_makes_them_but_no_current_song() {
        let offers = |id: &str, can_open_uri: bool| {
            Player {
                id: id.into(),
                can_open_uri,
                ..Default::default()
            }
            .has_suggestions()
        };
        assert!(offers(YOUTUBE_MUSIC, true) && offers("com.spotify.client", true));
        assert!(!offers(YOUTUBE_MUSIC, false));
        assert!(!offers("spotify:web:abc", true) && !offers("com.apple.Music", true));
    }
    #[test]
    fn repeat_and_shuffle_use_the_names_the_notch_and_the_extension_send() {
        let action = |json: &str| serde_json::from_str::<TransportAction>(json).unwrap();
        assert!(matches!(
            action(r#"{"kind":"repeat","mode":"one"}"#),
            TransportAction::Repeat { mode: Repeat::One }
        ));
        assert!(matches!(
            action(r#"{"kind":"shuffle","on":true}"#),
            TransportAction::Shuffle { on: true }
        ));
        let json = r#"{"shuffle":false,"repeat":"all","canRepeatOne":true}"#;
        let player: Player = serde_json::from_str(json).unwrap();
        assert_eq!(player.shuffle, Some(false));
        assert_eq!(player.repeat, Some(Repeat::All));
        assert!(player.can_repeat_one);
    }
    #[test]
    fn display_duration_never_changes_transport_bounds() {
        let mut player = Player {
            id: "browser:music.youtube.com".into(),
            track_id: "track".into(),
            duration: Some(171.237097),
            display_duration: Some(172.0),
            position: Some(153.0),
            can_seek: true,
            ..Player::default()
        };
        player.normalize_timeline();
        assert_eq!(player.display_duration, Some(172.0));
        assert_eq!(player.duration, Some(171.237097));
        assert!(TransportRequest {
            player_id: player.id.clone(),
            action: TransportAction::Seek {
                position: 171.5,
                track_id: "track".into()
            }
        }
        .validate(&player)
        .is_err());
        player.display_duration = Some(238.0);
        player.normalize_timeline();
        assert_eq!(player.display_duration, None);
    }
    #[test]
    fn rejects_stale_and_unsupported_transport_commands() {
        let mut player = Player {
            id: "spotify".into(),
            track_id: "track-a".into(),
            duration: Some(180.0),
            position: Some(30.0),
            can_seek: true,
            can_next: true,
            ..Player::default()
        };
        player.normalize_timeline();
        let request = |position, track: &str| TransportRequest {
            player_id: "spotify".into(),
            action: TransportAction::Seek {
                position,
                track_id: track.into(),
            },
        };
        assert!(request(60.0, "track-a").validate(&player).is_ok());
        for value in [f64::NAN, f64::INFINITY, -1.0, 180.0, 181.0] {
            assert!(request(value, "track-a").validate(&player).is_err());
        }
        assert!(request(60.0, "track-b").validate(&player).is_err());
        assert!(TransportRequest {
            player_id: "other".into(),
            action: TransportAction::Next
        }
        .validate(&player)
        .is_err());
        assert!(TransportRequest {
            player_id: "spotify".into(),
            action: TransportAction::Previous
        }
        .validate(&player)
        .is_err());
        player.duration = None;
        player.normalize_timeline();
        assert!(!player.can_seek);
    }
    #[test]
    fn legacy_players_do_not_advertise_new_controls() {
        let p: Player = serde_json::from_str(r#"{"id":"legacy","name":"Player"}"#).unwrap();
        assert!(!p.can_seek && !p.can_next && !p.can_previous);
        assert!(p.duration.is_none());
    }
}
