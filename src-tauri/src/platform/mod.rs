use crate::model::*;

#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "windows")]
mod windows;

/// Adapters live exclusively on the automation worker; native handles never cross IPC.
pub trait Platform: Send {
    fn context(&mut self, settings: &Settings) -> Result<Context>;
    fn permissions(&self) -> Permissions;
    fn request_permission(&self, kind: &str) -> Result<()>;
    fn players(&mut self, settings: &Settings) -> Result<Vec<Player>>;
    /// Fresh targeted metadata for interactive controls; adapters can avoid unrelated I/O.
    fn selected_player(&mut self, settings: &Settings) -> Result<Option<Player>> {
        Ok(selected(&self.players(settings)?, settings).cloned())
    }
    fn play(&mut self, player: &str, uri: Option<&str>) -> Result<()>;
    fn pause(&mut self, player: &str) -> Result<()>;
    fn volume(&mut self, player: &str, value: f64) -> Result<()>;
    /// A remote player can own one local fade/transition transaction.
    fn transition(
        &mut self,
        _player: &Player,
        _uri: Option<&str>,
        _pause: bool,
        _fade_ms: u64,
    ) -> Option<Result<()>> {
        None
    }
    /// Explicit user action only: a global toggle has no reliable target/state.
    fn media_key(&mut self) -> Result<()>;
    fn transport(&mut self, _player: &str, _action: &TransportAction) -> Result<()> {
        Err(err("Oynatıcı bu medya kontrolünü desteklemiyor"))
    }
    /// Add music after the current track without interrupting it.
    fn queue(&mut self, _player: &str, _uri: &str) -> Result<()> {
        Err(err("Bu oynatıcıda sıraya ekleme desteklenmiyor"))
    }
    /// Whether the player's current track is liked; `None` when it cannot tell.
    fn liked(&mut self, player: &Player) -> Option<bool> {
        player.liked
    }
    fn set_liked(&mut self, _player: &str, _track_id: &str, _liked: bool) -> Result<()> {
        Err(err("Bu oynatıcıda beğenme desteklenmiyor"))
    }
    /// The user's own playlists, for saving this track.
    fn playlists(&mut self, _player: &str, _track_id: &str) -> Result<Vec<Playlist>> {
        Err(err("Bu oynatıcıda listeye kaydetme desteklenmiyor"))
    }
    fn save(&mut self, _player: &str, _track_id: &str, _playlist: &str) -> Result<()> {
        Err(err("Bu oynatıcıda listeye kaydetme desteklenmiyor"))
    }
    /// The playlists and albums in the user's library.
    fn collection(&mut self, _player: &str) -> Result<Vec<SavedMusic>> {
        Err(err("Bu oynatıcıda kitaplık desteklenmiyor"))
    }
    /// The songs after the current one. Changes nothing.
    fn upcoming(&mut self, _player: &str) -> Result<Vec<SavedMusic>> {
        Err(err("Bu oynatıcının sırası okunamıyor"))
    }
    /// Songs the service suggests to the user; with `more`, others than last time. Changes nothing.
    fn suggestions(&mut self, _player: &str, _more: bool) -> Result<Vec<SavedMusic>> {
        Err(err("Bu oynatıcının önerileri okunamıyor"))
    }
    /// Changes one of the songs `upcoming` returned. Only a jump may touch playback.
    fn edit_queue(&mut self, _player: &str, _entry: &str, _edit: &QueueEdit) -> Result<()> {
        Err(err("Bu oynatıcının sırası değiştirilemiyor"))
    }
    fn lyrics(&mut self, _player: &str, _track_id: &str) -> Result<Lyrics> {
        Err(err("Bu oynatıcıda şarkı sözleri desteklenmiyor"))
    }
}

pub fn create() -> Box<dyn Platform> {
    #[cfg(target_os = "macos")]
    {
        Box::new(macos::MacOs::default())
    }
    #[cfg(target_os = "windows")]
    {
        Box::new(windows::Windows::default())
    }
    #[cfg(target_os = "linux")]
    {
        Box::new(linux::Linux::default())
    }
}

pub fn browser_app(id: &str, name: &str) -> bool {
    let s = format!("{id} {name}").to_lowercase();
    [
        "chrome",
        "chromium",
        "safari",
        "firefox",
        "msedge",
        "microsoft edge",
        "brave",
        "arc",
        "vivaldi",
        "opera",
    ]
    .iter()
    .any(|b| s.contains(b))
}

pub fn selected<'a>(players: &'a [Player], settings: &Settings) -> Option<&'a Player> {
    if settings.provider == Provider::Spotify && settings.spotify_web {
        return players
            .iter()
            .find(|p| p.id == settings.target_player && p.id.starts_with("spotify:web:"));
    }
    if settings.provider == Provider::Spotify {
        players
            .iter()
            .find(|p| p.id.to_lowercase().contains("spotify"))
    } else if !settings.target_player.is_empty() {
        players.iter().find(|p| p.id == settings.target_player)
    } else {
        None
    }
}
