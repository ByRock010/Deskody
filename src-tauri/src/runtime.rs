use crate::{
    browser::{Bridge, SharedBridge, WithBrowser},
    config::Store,
    engine::{self, Decision, Gate},
    media::{self, Controller},
    model::*,
    platform::{self, Platform},
};
use serde::{Deserialize, Serialize};
use std::{
    path::PathBuf,
    sync::{
        atomic::{AtomicU64, Ordering},
        mpsc, Arc, Mutex,
    },
    thread,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use tokio::sync::oneshot;

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    pub settings: Settings,
    pub status: Status,
    pub permissions: Permissions,
    pub players: Vec<Player>,
}
#[derive(Clone, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum QuickChange {
    Enabled { enabled: bool },
    Rule { id: String, enabled: bool },
    ToggleEnabled,
    Language { language: Language },
    Notch { enabled: bool },
    NotchNowPlaying { enabled: bool },
    NotchLiveAudio { enabled: bool },
    NotchBrowser { browser: Option<NotchBrowser> },
    NotchFullscreen { enabled: bool },
    OnboardingDone,
}

enum SettingsUpdate {
    Replace(Settings),
    Quick(QuickChange),
}
impl SettingsUpdate {
    fn apply(self, current: &Settings) -> Result<Settings> {
        let mut next = current.clone();
        match self {
            Self::Replace(settings) => next = settings,
            Self::Quick(QuickChange::Enabled { enabled }) => next.enabled = enabled,
            Self::Quick(QuickChange::Language { language }) => next.language = language,
            Self::Quick(QuickChange::Notch { enabled }) => next.notch_enabled = enabled,
            Self::Quick(QuickChange::NotchNowPlaying { enabled }) => {
                next.notch_now_playing = enabled
            }
            Self::Quick(QuickChange::NotchLiveAudio { enabled }) => next.notch_live_audio = enabled,
            Self::Quick(QuickChange::NotchBrowser { browser }) => next.notch_browser = browser,
            Self::Quick(QuickChange::NotchFullscreen { enabled }) => {
                next.notch_fullscreen = enabled
            }
            Self::Quick(QuickChange::OnboardingDone) => next.onboarding_done = true,
            Self::Quick(QuickChange::ToggleEnabled) => next.enabled = !next.enabled,
            Self::Quick(QuickChange::Rule { id, enabled }) => {
                next.rules
                    .iter_mut()
                    .find(|r| r.id == id)
                    .ok_or_else(|| err("Bu kural artık mevcut değil"))?
                    .enabled = enabled;
            }
        }
        crate::config::validate(&next)?;
        Ok(next)
    }
}

/// What "always play this here" saved.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Kept {
    pub app: String,
    pub music: String,
}

enum Command {
    Save(SettingsUpdate, oneshot::Sender<Result<Settings>>),
    Permission(String, oneshot::Sender<Result<Permissions>>),
    Media(String, oneshot::Sender<Result<()>>),
    PlayTarget(MusicItem, oneshot::Sender<Result<()>>),
    Queue(String, oneshot::Sender<Result<()>>),
    Like(LikeRequest, oneshot::Sender<Result<()>>),
    Playlists(String, String, oneshot::Sender<Result<Vec<Playlist>>>),
    SaveTo(SaveRequest, oneshot::Sender<Result<()>>),
    Collection(oneshot::Sender<Result<Vec<SavedMusic>>>),
    Upcoming(String, oneshot::Sender<Result<Vec<SavedMusic>>>),
    Suggestions(String, bool, oneshot::Sender<Result<Vec<SavedMusic>>>),
    EditQueue(QueueEditRequest, oneshot::Sender<Result<()>>),
    Lyrics(String, String, oneshot::Sender<Result<Lyrics>>),
    Keep(oneshot::Sender<Result<Kept>>),
    UndoKeep(oneshot::Sender<Result<()>>),
    Refresh,
    ContextChanged,
    ObserveMedia,
    ObserveCompact,
    Transport(TransportRequest, oneshot::Sender<Result<()>>),
    Shutdown(Option<oneshot::Sender<()>>),
}

pub struct Service {
    tx: mpsc::SyncSender<Command>,
    pub snapshot: Arc<Mutex<Snapshot>>,
    pub bridge: SharedBridge,
    cancel: Arc<AtomicU64>,
}
impl Service {
    pub fn start(directory: PathBuf, emit: impl Fn(Snapshot) + Send + 'static) -> Result<Self> {
        let store = Store::new(&directory);
        let (settings, error) = match store.start() {
            Ok(s) => (s, None),
            Err(e) => (
                // Never introduce the app over settings that merely failed to load.
                Settings {
                    onboarding_done: true,
                    ..Settings::default()
                },
                Some(format!(
                    "Ayarlar yüklenemedi; otomasyon kapalı. Dosya korunuyor: {e}"
                )),
            ),
        };
        let bridge = Arc::new(Mutex::new(Bridge::load(
            &directory,
            settings.browser_bridge,
        )?));
        let adapter = platform::create();
        let snapshot = Arc::new(Mutex::new(Snapshot {
            settings: settings.clone(),
            status: Status {
                error,
                decision: "Otomasyon kapalı".into(),
                ..Status::default()
            },
            permissions: adapter.permissions(),
            players: vec![],
        }));
        drop(adapter);
        let (tx, rx) = mpsc::sync_channel(32);
        let cancel = Arc::new(AtomicU64::new(0));
        let service = Self {
            tx,
            snapshot: snapshot.clone(),
            bridge: bridge.clone(),
            cancel: cancel.clone(),
        };
        thread::Builder::new()
            .name("music-automation".into())
            .spawn(move || {
                // Construct COM/D-Bus/AX handles on their owning thread.
                let adapter: Box<dyn Platform> = Box::new(WithBrowser {
                    native: Box::new(crate::spotify::WithSpotify::new(platform::create())),
                    bridge: bridge.clone(),
                    cancel: cancel.clone(),
                });
                worker(
                    store,
                    settings,
                    snapshot,
                    bridge,
                    cancel,
                    rx,
                    (emit, adapter),
                );
            })?;
        Ok(service)
    }
    pub fn get(&self) -> Result<Snapshot> {
        self.snapshot
            .lock()
            .map(|s| s.clone())
            .map_err(|_| err("Durum kilit hatası"))
    }
    pub async fn save(&self, settings: Settings) -> Result<Settings> {
        crate::config::validate(&settings)?;
        let (tx, rx) = oneshot::channel();
        self.cancel.fetch_add(1, Ordering::Relaxed);
        self.tx
            .try_send(Command::Save(SettingsUpdate::Replace(settings), tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await
            .map_err(|_| err("Otomasyon iş parçacığı kapandı"))?
    }
    pub async fn quick_change(&self, change: QuickChange) -> Result<Settings> {
        let (tx, rx) = oneshot::channel();
        if !matches!(
            change,
            QuickChange::Language { .. }
                | QuickChange::Notch { .. }
                | QuickChange::NotchNowPlaying { .. }
                | QuickChange::NotchLiveAudio { .. }
                | QuickChange::NotchBrowser { .. }
                | QuickChange::NotchFullscreen { .. }
                | QuickChange::OnboardingDone
        ) {
            self.cancel.fetch_add(1, Ordering::Relaxed);
        }
        self.tx
            .try_send(Command::Save(SettingsUpdate::Quick(change), tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await
            .map_err(|_| err("Otomasyon iş parçacığı kapandı"))?
    }
    pub async fn permission(&self, kind: String) -> Result<Permissions> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Permission(kind, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("İzin işlemi kapandı"))?
    }
    pub async fn media(&self, action: String) -> Result<()> {
        let (tx, rx) = oneshot::channel();
        self.cancel.fetch_add(1, Ordering::Relaxed);
        self.tx
            .try_send(Command::Media(action, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// Start a song or playlist the user picked, on the selected player only.
    pub async fn play_target(&self, target: MusicItem) -> Result<()> {
        let target = target.checked()?;
        let (tx, rx) = oneshot::channel();
        self.cancel.fetch_add(1, Ordering::Relaxed);
        self.tx
            .try_send(Command::PlayTarget(target, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// Add a song or list after the current track, on the selected player only.
    pub async fn queue(&self, target: String) -> Result<()> {
        let target = crate::config::media_uri(&target)?;
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Queue(target, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    pub async fn like(&self, request: LikeRequest) -> Result<()> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Like(request, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// The user's playlists on the player they are looking at.
    pub async fn playlists(&self, player: String, track: String) -> Result<Vec<Playlist>> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Playlists(player, track, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    pub async fn save_to_playlist(&self, request: SaveRequest) -> Result<()> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::SaveTo(request, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// The playlists and albums in the library of the selected player.
    pub async fn collection(&self) -> Result<Vec<SavedMusic>> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Collection(tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// The songs that follow on the player the user is looking at.
    pub async fn upcoming(&self, player: String) -> Result<Vec<SavedMusic>> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Upcoming(player, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// Songs the selected player's service suggests to the user; with `more`, the next ones.
    pub async fn suggestions(&self, player: String, more: bool) -> Result<Vec<SavedMusic>> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Suggestions(player, more, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// Reorder, remove or skip to one of the songs that follow.
    pub async fn edit_queue(&self, request: QueueEditRequest) -> Result<()> {
        let request = request.checked()?;
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::EditQueue(request, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// The words of the song on screen, even when the next one has just started.
    pub async fn lyrics(&self, player: String, track: String) -> Result<Lyrics> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Lyrics(player, track, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    /// Save the current music as the rule of the application in front.
    pub async fn keep_here(&self) -> Result<Kept> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::Keep(tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    pub async fn undo_keep(&self) -> Result<()> {
        let (tx, rx) = oneshot::channel();
        self.tx
            .try_send(Command::UndoKeep(tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    pub fn observe_compact(&self) {
        let _ = self.tx.try_send(Command::ObserveCompact);
    }
    pub fn observe_media(&self) {
        let _ = self.tx.try_send(Command::ObserveMedia);
    }
    pub async fn transport(&self, request: TransportRequest) -> Result<()> {
        let (tx, rx) = oneshot::channel();
        self.cancel.fetch_add(1, Ordering::Relaxed);
        self.tx
            .try_send(Command::Transport(request, tx))
            .map_err(|_| err("İşlem kuyruğu dolu"))?;
        rx.await.map_err(|_| err("Medya işlemi kapandı"))?
    }
    pub fn refresh(&self) {
        let _ = self.tx.try_send(Command::Refresh);
    }
    /// Read the context now instead of at the next poll. Keeps the settle delay.
    pub fn context_changed(&self) {
        let _ = self.tx.try_send(Command::ContextChanged);
    }
    pub fn shutdown(&self) {
        self.cancel.fetch_add(1, Ordering::Relaxed);
        let _ = self.tx.try_send(Command::Shutdown(None));
    }
    pub async fn stop(&self) {
        self.cancel.fetch_add(1, Ordering::Relaxed);
        let (tx, rx) = oneshot::channel();
        let queue = self.tx.clone();
        if tokio::task::spawn_blocking(move || queue.send(Command::Shutdown(Some(tx))).is_ok())
            .await
            .unwrap_or(false)
        {
            let _ = rx.await;
        }
    }
}

fn is_own_context(context: &Context) -> bool {
    context.app_id == "dev.musicoptimizer.desktop"
        || [
            "deskody",
            "deskody.exe",
            "music optimizer",
            "music-optimizer",
            "music-optimizer.exe",
        ]
        .contains(&context.app.to_lowercase().as_str())
}

/// The lock screen covers the application in use; it is not another one.
fn is_lock_screen(context: &Context) -> bool {
    context.screen_locked || context.app_id == "com.apple.loginwindow"
}

/// Pauses once per lock. Music the user starts while the screen is locked, with a media
/// key or from a phone, is theirs to keep.
#[derive(Default)]
struct ScreenLock {
    quiet: bool,
    released: bool,
}
impl ScreenLock {
    fn holds(&mut self, locked: bool, player: Option<&Player>) -> bool {
        if !locked {
            *self = Self::default();
            return false;
        }
        match player.and_then(|p| p.playing) {
            Some(false) => self.quiet = true,
            Some(true) if self.quiet => self.released = true,
            _ => {}
        }
        !self.released && player.is_some()
    }
}

fn log(status: &mut Status, message: String, level: &str) {
    if status
        .activity
        .first()
        .is_some_and(|a| a.message == message)
    {
        return;
    }
    status.activity.insert(
        0,
        Activity {
            time: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs(),
            message,
            level: level.into(),
            playback: None,
        },
    );
    status.activity.truncate(40);
}

fn publish_snapshot(
    settings: &Settings,
    status: &Status,
    players: &[Player],
    permissions: Permissions,
    shared: &Mutex<Snapshot>,
    emit: &impl Fn(Snapshot),
) {
    let snapshot = Snapshot {
        settings: settings.clone(),
        status: status.clone(),
        permissions,
        players: players.to_vec(),
    };
    if let Ok(mut state) = shared.lock() {
        *state = snapshot.clone();
    }
    emit(snapshot);
}

/// What "always play this here" would save now, if the player can start it again.
fn require_selected(adapter: &mut dyn Platform, settings: &Settings, player: &str) -> Result<()> {
    match adapter.selected_player(settings)? {
        Some(selected) if selected.id == player => Ok(()),
        _ => Err(err("Seçili oynatıcı değişti; tekrar deneyin")),
    }
}

fn keep_state(
    settings: &Settings,
    status: &Status,
    controller: &Controller,
    chosen: Option<&MusicItem>,
) -> Option<Keep> {
    let player = status.player.as_ref().filter(|p| p.can_open_uri)?;
    let active = settings
        .rules
        .iter()
        .find(|rule| Some(&rule.id) == status.active_rule.as_ref());
    if let Some(Rule {
        id,
        action:
            Action::Play {
                playlist: Some(playlist),
                track_label,
            },
        ..
    }) = active
    {
        let url = crate::config::media_uri(playlist).ok()?;
        if controller.follows(id, &url, player) {
            return Some(Keep {
                music: MusicItem {
                    kind: crate::search::Kind::All,
                    title: track_label.clone().unwrap_or_default(),
                    artist: String::new(),
                    url,
                },
                kept: true,
            });
        }
    }
    // A chosen list goes on through its songs; a chosen song ends with the next one.
    let song = |item: &MusicItem| {
        matches!(
            item.kind,
            crate::search::Kind::Track | crate::search::Kind::Video
        )
    };
    let music = chosen
        .filter(|item| {
            controller.has_chosen_music()
                && (!song(item)
                    || (!player.track_id.is_empty() && item.url.ends_with(&player.track_id)))
        })
        .cloned()
        .or_else(|| MusicItem::playing(player))
        .filter(|item| crate::config::target_for_settings(&item.url, settings))?;
    Some(Keep { music, kept: false })
}

/// The liked state costs a separate request on some players: ask once per track, and
/// again now and then because the user can also change it in the player.
#[derive(Default)]
struct Likes {
    known: Option<(String, Option<bool>, Instant)>,
}
impl Likes {
    fn fill(&self, player: &mut Player) {
        if let Some((track, liked, _)) = &self.known {
            if player.liked.is_none() && *track == player.track_id {
                player.liked = *liked;
            }
        }
    }
    fn refresh(&mut self, adapter: &mut dyn Platform, player: &mut Player) {
        if player.liked.is_some() || player.track_id.is_empty() {
            return;
        }
        if !self.known.as_ref().is_some_and(|(track, _, at)| {
            *track == player.track_id && at.elapsed() < Duration::from_secs(20)
        }) {
            let liked = adapter.liked(player);
            self.known = Some((player.track_id.clone(), liked, Instant::now()));
        }
        self.fill(player);
    }
}

fn refresh_command_player(
    adapter: &mut dyn Platform,
    settings: &Settings,
    status: &mut Status,
    players: &mut Vec<Player>,
    artwork: &crate::artwork::ArtworkCache,
) {
    // A successful command already reached the player. A subsequent metadata failure
    // must not turn it into a failed command or dispatch it a second time.
    if let Ok(Some(mut player)) = adapter.selected_player(settings) {
        player.normalize_timeline();
        player.artwork = artwork.resolve(player.artwork.as_deref());
        if let Some(existing) = players.iter_mut().find(|p| p.id == player.id) {
            *existing = player.clone();
        } else {
            players.push(player.clone());
        }
        status.player = Some(player);
    }
}

fn worker(
    store: Store,
    mut settings: Settings,
    shared: Arc<Mutex<Snapshot>>,
    bridge: SharedBridge,
    cancel: Arc<AtomicU64>,
    rx: mpsc::Receiver<Command>,
    (emit, mut adapter): (impl Fn(Snapshot), Box<dyn Platform>),
) {
    let mut controller = Controller::default();
    let mut gate = Gate::default();
    let mut status = shared.lock().map(|s| s.status.clone()).unwrap_or_default();
    let mut players = Vec::new();
    let mut next_poll = Instant::now();
    let mut retry_after = Instant::now();
    let mut failed_decision = None::<Decision>;
    let mut refresh = false;
    let mut media_until = Instant::now();
    let mut compact_until = Instant::now();
    let artwork = crate::artwork::ArtworkCache::new();
    let mut effect_error = status.error.clone();
    let mut last_call_audio = None::<Instant>;
    let mut screen_lock = ScreenLock::default();
    let mut bypass_media_interrupt = false;
    let mut chosen = None::<MusicItem>;
    let mut likes = Likes::default();
    // The rules before and after the last "always play this here".
    let mut undo_keep = None::<(Vec<Rule>, Vec<Rule>)>;
    loop {
        let wait = next_poll.saturating_duration_since(Instant::now());
        match rx.recv_timeout(wait) {
            Ok(Command::Shutdown(reply)) => {
                if let Some(reply) = reply {
                    let _ = reply.send(());
                }
                break;
            }
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
            Ok(Command::Save(update, reply)) => {
                let result = update.apply(&settings).and_then(|next| {
                    store.save(&next)?;
                    let mut presentation = settings.clone();
                    presentation.language = next.language;
                    presentation.notch_enabled = next.notch_enabled;
                    presentation.notch_now_playing = next.notch_now_playing;
                    presentation.notch_live_audio = next.notch_live_audio;
                    presentation.notch_browser = next.notch_browser;
                    presentation.notch_fullscreen = next.notch_fullscreen;
                    presentation.onboarding_done = next.onboarding_done;
                    let presentation_only = presentation == next;
                    let reset_player = next.provider != settings.provider
                        || next.spotify_web != settings.spotify_web
                        || next.spotify_client_id != settings.spotify_client_id
                        || next.target_player != settings.target_player
                        || next.enabled != settings.enabled;
                    let reset_rule = next.rules != settings.rules
                        && engine::evaluate(&next, &status.context)
                            != engine::evaluate(&settings, &status.context);
                    settings = next;
                    if !settings.notch_enabled || !settings.notch_now_playing {
                        compact_until = Instant::now();
                    }
                    if reset_player {
                        controller.relinquish();
                        bypass_media_interrupt = false;
                    } else if reset_rule {
                        controller.reset_rule_playback();
                    }
                    if !presentation_only {
                        gate.reset();
                        retry_after = Instant::now();
                        if let Ok(mut b) = bridge.lock() {
                            b.set_enabled(settings.browser_bridge);
                        }
                        status.error = None;
                        effect_error = None;
                    }
                    log(&mut status, "Ayarlar kaydedildi".into(), "info");
                    // Publish committed settings before acknowledging the command. A second
                    // window must never read the pre-save snapshot after a successful write.
                    let committed = if let Ok(mut state) = shared.lock() {
                        state.settings = settings.clone();
                        Some(state.clone())
                    } else {
                        None
                    };
                    if let Some(snapshot) = committed {
                        emit(snapshot);
                    }
                    Ok(settings.clone())
                });
                let _ = reply.send(result);
                refresh = true;
                next_poll = Instant::now();
            }
            Ok(Command::Permission(kind, reply)) => {
                let result = adapter
                    .request_permission(&kind)
                    .map(|_| adapter.permissions());
                let _ = reply.send(result);
                refresh = true;
                next_poll = Instant::now();
            }
            Ok(Command::Refresh) => {
                effect_error = None;
                gate.reset();
                retry_after = Instant::now();
                refresh = true;
                next_poll = Instant::now();
            }
            Ok(Command::ContextChanged) => {
                if settings.enabled {
                    next_poll = Instant::now();
                }
            }
            Ok(Command::ObserveCompact) => {
                if !settings.notch_enabled || !settings.notch_now_playing {
                    continue;
                }
                let was_idle = compact_until <= Instant::now();
                compact_until = Instant::now() + Duration::from_secs(12);
                if was_idle {
                    next_poll = Instant::now();
                }
            }
            Ok(Command::ObserveMedia) => {
                let was_idle = media_until <= Instant::now();
                media_until = Instant::now() + Duration::from_secs(6);
                if was_idle {
                    next_poll = Instant::now();
                }
            }
            Ok(Command::Transport(request, reply)) => {
                let mode = request.action.clone();
                let result: Result<()> = (|| {
                    // Re-read capabilities and identity when dequeuing: the UI may be stale.
                    let mut player = adapter
                        .selected_player(&settings)?
                        .ok_or_else(|| err("Önce açık bir oynatıcı seçin"))?;
                    player.normalize_timeline();
                    request.validate(&player)?;
                    adapter.transport(&player.id, &request.action)?;
                    // Keep rule/playlist ownership. A skip or seek is not a new rule.
                    controller.transport_requested();
                    Ok(())
                })();
                status.error = result.as_ref().err().map(ToString::to_string);
                if result.is_ok() {
                    refresh_command_player(
                        adapter.as_mut(),
                        &settings,
                        &mut status,
                        &mut players,
                        &artwork,
                    );
                    if let Some(player) = &mut status.player {
                        likes.fill(player);
                        // The player accepted it, but may still report the previous state.
                        match mode {
                            TransportAction::Shuffle { on } => player.shuffle = Some(on),
                            TransportAction::Repeat { mode } => player.repeat = Some(mode),
                            _ => {}
                        }
                    }
                }
                status.manual_override = controller.is_manually_paused();
                status.keep = keep_state(&settings, &status, &controller, chosen.as_ref());
                publish_snapshot(
                    &settings,
                    &status,
                    &players,
                    adapter.permissions(),
                    &shared,
                    &emit,
                );
                let _ = reply.send(result);
                refresh = true;
                next_poll = Instant::now();
            }
            Ok(Command::Media(action, reply)) => {
                let result = match action.as_str() {
                    "resumeAutomation" => {
                        controller.relinquish();
                        gate.reset();
                        bypass_media_interrupt = false;
                        Ok(())
                    }
                    "mediaKey" => {
                        controller.pause_manually();
                        adapter.media_key()
                    }
                    "pause" => {
                        if let Some(player) = platform::selected(&players, &settings) {
                            adapter
                                .pause(&player.id)
                                .map(|_| controller.pause_manually())
                        } else {
                            Err(err("Önce açık bir oynatıcı seçin"))
                        }
                    }
                    "play" => {
                        if let Some(player) = platform::selected(&players, &settings) {
                            adapter.play(&player.id, None).map(|_| {
                                bypass_media_interrupt =
                                    engine::evaluate(&settings, &status.context)
                                        .is_media_interrupt();
                                if bypass_media_interrupt {
                                    controller.continue_interrupted_playback();
                                    status.media_interrupted = false;
                                } else if controller.has_chosen_music() {
                                    // Resuming the user's own pick must not replace it.
                                    controller.choose_music(&player.id);
                                } else {
                                    controller.relinquish();
                                }
                                gate.reset();
                            })
                        } else {
                            Err(err("Önce açık bir oynatıcı seçin"))
                        }
                    }
                    _ => Err(err("Bilinmeyen medya komutu")),
                };
                status.error = result.as_ref().err().map(ToString::to_string);
                if result.is_ok() {
                    refresh_command_player(
                        adapter.as_mut(),
                        &settings,
                        &mut status,
                        &mut players,
                        &artwork,
                    );
                    if let Some(player) = &mut status.player {
                        likes.fill(player);
                    }
                }
                status.manual_override = controller.is_manually_paused();
                status.keep = keep_state(&settings, &status, &controller, chosen.as_ref());
                publish_snapshot(
                    &settings,
                    &status,
                    &players,
                    adapter.permissions(),
                    &shared,
                    &emit,
                );
                let _ = reply.send(result);
                refresh = true;
                next_poll = Instant::now();
            }
            Ok(Command::PlayTarget(target, reply)) => {
                let result: Result<()> = (|| {
                    // The source may have changed after the search returned.
                    if !crate::config::target_for_settings(&target.url, &settings) {
                        return Err(err("Bu şarkı başka bir müzik kaynağına ait."));
                    }
                    let player = adapter
                        .selected_player(&settings)?
                        .ok_or_else(|| err("Önce açık bir oynatıcı seçin"))?;
                    media::require_open(&player)?;
                    adapter.play(&player.id, Some(&target.url))?;
                    bypass_media_interrupt = settings.enabled
                        && engine::evaluate(&settings, &status.context).is_media_interrupt();
                    if bypass_media_interrupt {
                        status.media_interrupted = false;
                    }
                    controller.choose_music(&player.id);
                    chosen = Some(target);
                    Ok(())
                })();
                status.error = result.as_ref().err().map(ToString::to_string);
                if result.is_ok() {
                    refresh_command_player(
                        adapter.as_mut(),
                        &settings,
                        &mut status,
                        &mut players,
                        &artwork,
                    );
                    if let Some(player) = &mut status.player {
                        likes.fill(player);
                    }
                }
                status.manual_override = controller.is_manually_paused();
                status.keep = keep_state(&settings, &status, &controller, chosen.as_ref());
                publish_snapshot(
                    &settings,
                    &status,
                    &players,
                    adapter.permissions(),
                    &shared,
                    &emit,
                );
                let _ = reply.send(result);
                refresh = true;
                next_poll = Instant::now();
            }
            Ok(Command::Queue(target, reply)) => {
                let result: Result<()> = (|| {
                    if !crate::config::target_for_settings(&target, &settings) {
                        return Err(err("Bu şarkı başka bir müzik kaynağına ait."));
                    }
                    let player = adapter
                        .selected_player(&settings)?
                        .ok_or_else(|| err("Önce açık bir oynatıcı seçin"))?;
                    if !player.can_queue {
                        return Err(err("Sıraya eklemek için önce bir şarkı çal."));
                    }
                    adapter.queue(&player.id, &target)
                })();
                let _ = reply.send(result);
            }
            Ok(Command::Like(request, reply)) => {
                let result: Result<()> = (|| {
                    let player = adapter
                        .selected_player(&settings)?
                        .ok_or_else(|| err("Önce açık bir oynatıcı seçin"))?;
                    request.validate(&player)?;
                    adapter.set_liked(&player.id, &player.track_id, request.liked)?;
                    likes.known = Some((player.track_id, Some(request.liked), Instant::now()));
                    Ok(())
                })();
                if result.is_ok() {
                    if let Some(player) = &mut status.player {
                        if player.track_id == request.track_id {
                            player.liked = Some(request.liked);
                        }
                    }
                    publish_snapshot(
                        &settings,
                        &status,
                        &players,
                        adapter.permissions(),
                        &shared,
                        &emit,
                    );
                }
                let _ = reply.send(result);
            }
            Ok(Command::Playlists(player, track, reply)) => {
                let result = require_selected(adapter.as_mut(), &settings, &player)
                    .and_then(|()| adapter.playlists(&player, &track));
                let _ = reply.send(result);
            }
            Ok(Command::SaveTo(request, reply)) => {
                // The song the user chose to save, even when the next one has started.
                let result = require_selected(adapter.as_mut(), &settings, &request.player_id)
                    .and_then(|()| {
                        adapter.save(&request.player_id, &request.track_id, &request.playlist)
                    });
                let _ = reply.send(result);
            }
            Ok(Command::Collection(reply)) => {
                let result = adapter
                    .selected_player(&settings)
                    .and_then(|player| player.ok_or_else(|| err("Önce açık bir oynatıcı seçin")))
                    .and_then(|player| adapter.collection(&player.id));
                let _ = reply.send(result);
            }
            Ok(Command::Upcoming(player, reply)) => {
                let result = require_selected(adapter.as_mut(), &settings, &player)
                    .and_then(|()| adapter.upcoming(&player));
                let _ = reply.send(result);
            }
            Ok(Command::Suggestions(player, more, reply)) => {
                let result = require_selected(adapter.as_mut(), &settings, &player)
                    .and_then(|()| adapter.suggestions(&player, more));
                let _ = reply.send(result);
            }
            Ok(Command::EditQueue(request, reply)) => {
                let plays = request.edit == QueueEdit::Play;
                let result = require_selected(adapter.as_mut(), &settings, &request.player_id)
                    .and_then(|()| {
                        adapter.edit_queue(&request.player_id, &request.entry, &request.edit)
                    });
                if plays && result.is_ok() {
                    // Like a skip: the rule and its playlist stay in effect.
                    controller.transport_requested();
                    status.error = None;
                    refresh_command_player(
                        adapter.as_mut(),
                        &settings,
                        &mut status,
                        &mut players,
                        &artwork,
                    );
                    if let Some(player) = &mut status.player {
                        likes.fill(player);
                    }
                    status.manual_override = controller.is_manually_paused();
                    status.keep = keep_state(&settings, &status, &controller, chosen.as_ref());
                    publish_snapshot(
                        &settings,
                        &status,
                        &players,
                        adapter.permissions(),
                        &shared,
                        &emit,
                    );
                    refresh = true;
                    next_poll = Instant::now();
                }
                let _ = reply.send(result);
            }
            Ok(Command::Lyrics(player, track, reply)) => {
                let result = require_selected(adapter.as_mut(), &settings, &player)
                    .and_then(|()| adapter.lyrics(&player, &track));
                let _ = reply.send(result);
            }
            Ok(Command::Keep(reply)) => {
                let result: Result<Kept> = (|| {
                    if !settings.enabled {
                        return Err(err("Önce akış kontrolünü aç."));
                    }
                    status.player = adapter.selected_player(&settings)?;
                    let player = status
                        .player
                        .clone()
                        .ok_or_else(|| err("Önce açık bir oynatıcı seçin"))?;
                    media::require_open(&player)?;
                    let music = keep_state(&settings, &status, &controller, chosen.as_ref())
                        .ok_or_else(|| err("Çalan müziğin bağlantısı bulunamadı."))?
                        .music;
                    // The notch never takes the front, so this is the user's application.
                    let mut context = adapter.context(&settings)?;
                    if is_own_context(&context) {
                        context = status.last_context.clone().unwrap_or_default();
                    }
                    let (next, id) = crate::keep::rule_for(&settings, &context, &music)?;
                    store.save(&next)?;
                    undo_keep = Some((settings.rules.clone(), next.rules.clone()));
                    settings = next;
                    controller.keep(&player, &id, &music.url);
                    gate.reset();
                    retry_after = Instant::now();
                    log(&mut status, "Ayarlar kaydedildi".into(), "info");
                    Ok(Kept {
                        app: context.app,
                        music: music.label(),
                    })
                })();
                if let Some(player) = &mut status.player {
                    player.normalize_timeline();
                    player.artwork = artwork.resolve(player.artwork.as_deref());
                    likes.fill(player);
                }
                status.manual_override = controller.is_manually_paused();
                publish_snapshot(
                    &settings,
                    &status,
                    &players,
                    adapter.permissions(),
                    &shared,
                    &emit,
                );
                let _ = reply.send(result);
                refresh = true;
                next_poll = Instant::now();
            }
            Ok(Command::UndoKeep(reply)) => {
                let result: Result<()> = (|| {
                    let (before, after) = undo_keep
                        .take()
                        .ok_or_else(|| err("Geri alınacak bir kural yok."))?;
                    if settings.rules != after {
                        return Err(err(
                            "Kurallar bu arada değişti. Ana pencereden düzenleyebilirsin.",
                        ));
                    }
                    let next = Settings {
                        rules: before,
                        ..settings.clone()
                    };
                    store.save(&next)?;
                    settings = next;
                    if settings.enabled {
                        if let Some(player) = &status.player {
                            controller.undo_keep(&player.id);
                        }
                        gate.reset();
                        retry_after = Instant::now();
                    }
                    log(&mut status, "Ayarlar kaydedildi".into(), "info");
                    Ok(())
                })();
                publish_snapshot(
                    &settings,
                    &status,
                    &players,
                    adapter.permissions(),
                    &shared,
                    &emit,
                );
                let _ = reply.send(result);
                refresh = true;
                next_poll = Instant::now();
            }
            Err(mpsc::RecvTimeoutError::Timeout) => {
                let generation = cancel.load(Ordering::Relaxed);
                status.error = effect_error.clone();
                if settings.enabled
                    || refresh
                    || Instant::now() < media_until
                    || Instant::now() < compact_until
                {
                    match adapter.players(&settings) {
                        Ok(p) => {
                            players = p;
                            for player in &mut players {
                                player.normalize_timeline();
                            }
                            let selected =
                                platform::selected(&players, &settings).map(|p| p.id.clone());
                            for player in &mut players {
                                if Some(&player.id) == selected.as_ref() {
                                    if Instant::now() < media_until {
                                        likes.refresh(adapter.as_mut(), player);
                                    } else {
                                        likes.fill(player);
                                    }
                                }
                                player.artwork = if Some(&player.id) == selected.as_ref()
                                    && (Instant::now() < media_until
                                        || Instant::now() < compact_until)
                                {
                                    artwork.resolve(player.artwork.as_deref())
                                } else {
                                    None
                                };
                            }
                        }
                        Err(e) => {
                            players.clear();
                            status.error = Some(e.to_string());
                        }
                    }
                    let next_player = platform::selected(&players, &settings).cloned();
                    if status.player.as_ref().map(|p| &p.id) != next_player.as_ref().map(|p| &p.id)
                    {
                        gate.reset();
                        controller.player_changed();
                        retry_after = Instant::now();
                    }
                    status.player = next_player;
                    controller.observe(status.player.as_ref());
                }
                if settings.enabled {
                    match adapter.context(&settings) {
                        Ok(mut context) => {
                            // A quick-control window must not become a new music context.
                            // Keep the last external app while either Deskody window has focus.
                            if is_own_context(&context) || is_lock_screen(&context) {
                                if let Some(previous) = &status.last_context {
                                    context = Context {
                                        other_audio: context.other_audio,
                                        browser_audio: context.browser_audio,
                                        call_audio: context.call_audio,
                                        screen_locked: context.screen_locked,
                                        ..previous.clone()
                                    };
                                }
                            }
                            if let Some(url) =
                                context.url.as_ref().and_then(|u| url::Url::parse(u).ok())
                            {
                                let mut url = url;
                                url.set_query(None);
                                url.set_fragment(None);
                                let _ = url.set_username("");
                                let _ = url.set_password(None);
                                context.url = Some(url.to_string());
                            }
                            // Exclude the selected player when detecting competing media sessions.
                            let native_audio_known = context.other_audio.is_some();
                            let foreign = players.iter().any(|p| {
                                Some(&p.id) != status.player.as_ref().map(|p| &p.id)
                                    && !p.id.starts_with("spotify:web:")
                                    && p.playing == Some(true)
                                    && !(context.browser_audio.is_some()
                                        && platform::browser_app(&p.id, &p.name))
                            });
                            if foreign {
                                context.other_audio = Some(true);
                            }
                            let now = Instant::now();
                            if context.call_audio {
                                last_call_audio = Some(now);
                            }
                            // Keep the interruption during short gaps in the ringtone.
                            context.call_audio = last_call_audio.is_some_and(|last| {
                                now.duration_since(last) < Duration::from_secs(4)
                                    || !native_audio_known
                            });
                            if !context.call_audio {
                                last_call_audio = None;
                            }
                            context.screen_locked =
                                screen_lock.holds(context.screen_locked, status.player.as_ref());
                            let mut decision = engine::evaluate(&settings, &context);
                            // Continuing during a call says nothing about locking the screen.
                            let locked = settings.pause_on_lock && context.screen_locked;
                            if bypass_media_interrupt && !locked {
                                if decision.is_media_interrupt() {
                                    decision = match engine::evaluate_rules(&settings, &context) {
                                        pause @ Decision::Pause { .. } => pause,
                                        _ => Decision::Hold,
                                    };
                                } else {
                                    bypass_media_interrupt = false;
                                }
                            }
                            if !is_own_context(&context)
                                && context.app_id != "com.apple.loginwindow"
                                && !context.app.is_empty()
                            {
                                status.last_context = Some(Context {
                                    screen_locked: false,
                                    ..context.clone()
                                });
                            }
                            status.context = context;
                            status.media_interrupted = decision.is_media_interrupt();
                            status.active_rule = decision.rule_id().map(str::to_owned);
                            status.decision = match &decision {
                                Decision::Hold => "Eşleşen kural bekleniyor".into(),
                                Decision::Pause { reason, .. } => reason.clone(),
                                Decision::Play { name, .. } => name.clone(),
                            };
                            // The retry delay belongs to the decision that failed.
                            if failed_decision.as_ref().is_some_and(|d| *d != decision) {
                                failed_decision = None;
                                retry_after = now;
                            }
                            let settle = Duration::from_millis(settings.settle_ms);
                            let ready = now >= retry_after;
                            let changed = ready
                                .then(|| gate.update(decision.clone(), now, settle))
                                .flatten();
                            let manual_pause_released = controller.observe_work_rule(
                                &decision,
                                ready && gate.candidate_is_stable(now, settle),
                            );
                            if ready {
                                // Reassert an interrupt if the user/player resumes while video is still active.
                                let interrupt = matches!(decision, Decision::Pause { .. })
                                    && status
                                        .player
                                        .as_ref()
                                        .is_some_and(|p| p.playing == Some(true));
                                let resume_work_rule = manual_pause_released
                                    && matches!(decision, Decision::Play { .. });
                                if changed.is_some() || interrupt || resume_work_rule {
                                    let result = if matches!(decision, Decision::Hold)
                                        && !controller.has_interrupted_playback()
                                    {
                                        controller.leave_context();
                                        Ok(())
                                    } else if let Some(player) = &status.player {
                                        controller.apply(
                                            adapter.as_mut(),
                                            player,
                                            &decision,
                                            settings.fade_ms,
                                            &cancel,
                                            generation,
                                        )
                                    } else {
                                        Err(err("Seçili oynatıcı bulunamadı. Spotify veya seçtiğiniz müzik uygulamasını açın."))
                                    };
                                    match result {
                                        Ok(()) => {
                                            status.error = None;
                                            effect_error = None;
                                            if !matches!(decision, Decision::Hold) {
                                                let message = status.decision.clone();
                                                let app = &status.context.app;
                                                let player = status
                                                    .player
                                                    .as_ref()
                                                    .map(|p| p.name.as_str())
                                                    .unwrap_or("Oynatıcı yok");
                                                let action = if controller.is_manually_paused() {
                                                    "Elle duraklatıldı; otomasyon bekliyor"
                                                } else if matches!(decision, Decision::Pause { .. })
                                                {
                                                    "Duraklat"
                                                } else {
                                                    "Çal"
                                                };
                                                let playback = PlaybackActivity {
                                                    app: app.clone(),
                                                    reason: message.clone(),
                                                    rule_name: status.active_rule.is_some(),
                                                    player: player.into(),
                                                    action: action.into(),
                                                };
                                                let message = format!(
                                                    "{app} · {message} → {player}: {action}"
                                                );
                                                log(&mut status, message, "info");
                                                if let Some(entry) = status.activity.first_mut() {
                                                    entry.playback = Some(playback);
                                                }
                                            }
                                        }
                                        Err(e) => {
                                            let message = e.to_string();
                                            status.error = Some(message.clone());
                                            effect_error = Some(message.clone());
                                            log(&mut status, message, "error");
                                            gate.reset();
                                            retry_after = Instant::now() + Duration::from_secs(10);
                                            failed_decision = Some(decision.clone());
                                        }
                                    }
                                }
                            }
                        }
                        Err(e) => {
                            status.context = Context::default();
                            status.media_interrupted = false;
                            status.active_rule = None;
                            status.error = Some(e.to_string());
                            status.decision = "Bağlam okunamıyor".into();
                            gate.reset();
                        }
                    }
                } else {
                    status.decision = "Otomasyon kapalı".into();
                    status.active_rule = None;
                    status.media_interrupted = false;
                    status.context = Context::default();
                }
                status.enabled = settings.enabled;
                status.manual_override = controller.is_manually_paused();
                status.keep = keep_state(&settings, &status, &controller, chosen.as_ref());
                status.bridge_connected = bridge.lock().ok().and_then(|b| b.sample()).is_some();
                if let Some(error) =
                    bridge
                        .lock()
                        .ok()
                        .and_then(|b| if b.enabled { b.error.clone() } else { None })
                {
                    status.error = Some(error);
                }
                publish_snapshot(
                    &settings,
                    &status,
                    &players,
                    adapter.permissions(),
                    &shared,
                    &emit,
                );
                refresh = false;
                next_poll = Instant::now()
                    + Duration::from_millis(if Instant::now() < media_until {
                        settings.poll_ms.min(1000)
                    } else if Instant::now() < compact_until {
                        if settings.enabled {
                            settings.poll_ms.min(3000)
                        } else {
                            3000
                        }
                    } else if settings.enabled {
                        settings.poll_ms
                    } else {
                        10000
                    });
                // Act when the settle delay ends, not at the first poll after it.
                if settings.enabled && Instant::now() >= retry_after {
                    let settle = Duration::from_millis(settings.settle_ms);
                    if let Some(remaining) = gate.remaining(Instant::now(), settle) {
                        next_poll = next_poll
                            .min(Instant::now() + remaining.max(Duration::from_millis(50)));
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Input {
        context: Context,
        player: Option<Player>,
        calls: Vec<String>,
    }
    struct Fake(Arc<Mutex<Input>>);
    impl Platform for Fake {
        fn context(&mut self, _: &Settings) -> Result<Context> {
            Ok(self.0.lock().unwrap().context.clone())
        }
        fn permissions(&self) -> Permissions {
            Permissions {
                accessibility: true,
                automation: String::new(),
                platform: "Test".into(),
                capabilities: vec![],
                grants: vec![],
            }
        }
        fn request_permission(&self, _: &str) -> Result<()> {
            Ok(())
        }
        fn players(&mut self, _: &Settings) -> Result<Vec<Player>> {
            Ok(self.0.lock().unwrap().player.iter().cloned().collect())
        }
        fn play(&mut self, id: &str, uri: Option<&str>) -> Result<()> {
            let mut input = self.0.lock().unwrap();
            assert_eq!(input.player.as_ref().unwrap().id, id);
            input
                .calls
                .push(format!("play:{}", uri.unwrap_or("resume")));
            input.player.as_mut().unwrap().playing = Some(true);
            Ok(())
        }
        fn pause(&mut self, id: &str) -> Result<()> {
            let mut input = self.0.lock().unwrap();
            assert_eq!(input.player.as_ref().unwrap().id, id);
            input.calls.push("pause".into());
            input.player.as_mut().unwrap().playing = Some(false);
            Ok(())
        }
        fn transport(&mut self, id: &str, action: &TransportAction) -> Result<()> {
            let mut input = self.0.lock().unwrap();
            assert_eq!(input.player.as_ref().unwrap().id, id);
            match action {
                TransportAction::Seek { position, .. } => {
                    input.player.as_mut().unwrap().position = Some(*position);
                    input.calls.push("seek".into());
                }
                TransportAction::Next | TransportAction::Previous => {
                    input.player.as_mut().unwrap().track_id = "track-b".into();
                    input.calls.push("skip".into());
                }
                TransportAction::Shuffle { on } => input.calls.push(format!("shuffle:{on}")),
                TransportAction::Repeat { mode } => input.calls.push(format!("repeat:{mode:?}")),
            }
            Ok(())
        }
        fn volume(&mut self, _: &str, _: f64) -> Result<()> {
            unreachable!("fade disabled in worker tests")
        }
        fn queue(&mut self, id: &str, uri: &str) -> Result<()> {
            let mut input = self.0.lock().unwrap();
            assert_eq!(input.player.as_ref().unwrap().id, id);
            input.calls.push(format!("queue:{uri}"));
            Ok(())
        }
        fn set_liked(&mut self, _: &str, track: &str, liked: bool) -> Result<()> {
            let call = format!("like:{track}:{liked}");
            self.0.lock().unwrap().calls.push(call);
            Ok(())
        }
        fn playlists(&mut self, _: &str, _: &str) -> Result<Vec<Playlist>> {
            Ok(vec![Playlist {
                id: "list".into(),
                title: "Study".into(),
                saved: false,
            }])
        }
        fn collection(&mut self, player: &str) -> Result<Vec<SavedMusic>> {
            Ok(vec![SavedMusic {
                kind: crate::search::Kind::Playlist,
                title: player.into(),
                artist: String::new(),
                detail: String::new(),
                url: LIST.into(),
                cover: None,
                entry: String::new(),
            }])
        }
        fn upcoming(&mut self, player: &str) -> Result<Vec<SavedMusic>> {
            self.collection(player)
        }
        fn suggestions(&mut self, player: &str, _: bool) -> Result<Vec<SavedMusic>> {
            self.collection(player)
        }
        fn edit_queue(&mut self, _: &str, entry: &str, edit: &QueueEdit) -> Result<()> {
            let mut input = self.0.lock().unwrap();
            if *edit == QueueEdit::Play {
                input.player.as_mut().unwrap().track_id = entry.into();
            }
            input.calls.push(format!("edit:{entry}:{edit:?}"));
            Ok(())
        }
        fn lyrics(&mut self, _: &str, track: &str) -> Result<Lyrics> {
            Ok(Lyrics {
                text: track.into(),
                source: String::new(),
            })
        }
        fn save(&mut self, _: &str, track: &str, playlist: &str) -> Result<()> {
            let call = format!("save:{track}:{playlist}");
            self.0.lock().unwrap().calls.push(call);
            Ok(())
        }
        fn media_key(&mut self) -> Result<()> {
            unreachable!("rules must never send a global toggle")
        }
    }

    fn pick(url: &str) -> MusicItem {
        MusicItem {
            kind: if url.contains("playlist") {
                crate::search::Kind::Playlist
            } else {
                crate::search::Kind::Track
            },
            title: "Picked".into(),
            artist: "Artist".into(),
            url: url.into(),
        }
    }

    struct Harness {
        service: Service,
        input: Arc<Mutex<Input>>,
        events: mpsc::Receiver<Snapshot>,
        directory: tempfile::TempDir,
    }
    impl Harness {
        fn new(mut settings: Settings) -> Self {
            settings.enabled = true;
            settings.poll_ms = 750;
            settings.settle_ms = 500;
            settings.fade_ms = 0;
            let directory = tempfile::tempdir().unwrap();
            let store = Store::new(directory.path());
            store.save(&settings).unwrap();
            let settings = store.load().unwrap();
            let bridge = Arc::new(Mutex::new(Bridge::load(directory.path(), false).unwrap()));
            let input = Arc::new(Mutex::new(Input {
                context: Context {
                    app: "Code".into(),
                    app_id: "com.microsoft.VSCode".into(),
                    ..Context::default()
                },
                player: Some(Player {
                    id: settings.target_player.clone(),
                    name: "Test player".into(),
                    playing: Some(true),
                    can_play: true,
                    can_pause: true,
                    can_open_uri: true,
                    ..Player::default()
                }),
                calls: vec![],
            }));
            let adapter = Fake(input.clone());
            let shared = Arc::new(Mutex::new(Snapshot {
                settings: settings.clone(),
                status: Status::default(),
                permissions: adapter.permissions(),
                players: vec![],
            }));
            let cancel = Arc::new(AtomicU64::new(0));
            let (tx, rx) = mpsc::sync_channel(32);
            let (send, events) = mpsc::channel();
            let service = Service {
                tx,
                snapshot: shared.clone(),
                bridge: bridge.clone(),
                cancel: cancel.clone(),
            };
            thread::spawn(move || {
                worker(
                    store,
                    settings,
                    shared,
                    bridge,
                    cancel,
                    rx,
                    (
                        move |s| {
                            let _ = send.send(s);
                        },
                        Box::new(adapter),
                    ),
                )
            });
            Self {
                service,
                input,
                events,
                directory,
            }
        }
        fn wait(&self, predicate: impl Fn(&Snapshot) -> bool) -> Snapshot {
            let deadline = Instant::now() + Duration::from_secs(10);
            loop {
                let snapshot = self
                    .events
                    .recv_timeout(deadline.saturating_duration_since(Instant::now()))
                    .expect("worker did not reach the expected state");
                if predicate(&snapshot) {
                    return snapshot;
                }
            }
        }
    }
    impl Drop for Harness {
        fn drop(&mut self) {
            self.service.shutdown();
        }
    }

    #[tokio::test]
    async fn manual_pause_blocks_the_first_pending_play_until_automation_resumes() {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules.truncate(1);
        let rule = settings.rules[0].id.clone();
        let harness = Harness::new(settings);
        harness.wait(|s| s.status.active_rule.as_deref() == Some(rule.as_str()));
        assert!(harness.input.lock().unwrap().calls.is_empty());

        harness.service.media("pause".into()).await.unwrap();
        let settled = harness.wait(|s| {
            s.status
                .activity
                .iter()
                .any(|entry| entry.playback.is_some())
        });
        assert_eq!(harness.input.lock().unwrap().calls, ["pause"]);
        assert!(settled.status.manual_override);

        harness
            .service
            .media("resumeAutomation".into())
            .await
            .unwrap();
        let resumed = harness.wait(|s| {
            s.status
                .activity
                .iter()
                .any(|entry| entry.playback.as_ref().is_some_and(|p| p.action == "Çal"))
        });
        assert_eq!(
            harness.input.lock().unwrap().calls,
            ["pause", "play:resume"]
        );
        assert!(!resumed.status.manual_override);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn returning_to_the_previous_rule_after_pausing_in_a_new_context_resumes_play() {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules.truncate(2);
        let code_rule = settings.rules[0].id.clone();
        let terminal_rule = settings.rules[1].id.clone();
        let harness = Harness::new(settings);
        let code = harness
            .wait(|s| {
                s.status
                    .activity
                    .iter()
                    .any(|entry| entry.playback.is_some())
            })
            .status
            .context;

        harness.input.lock().unwrap().context = Context {
            app: "Terminal".into(),
            app_id: "com.apple.Terminal".into(),
            ..Context::default()
        };
        harness.wait(|s| s.status.active_rule.as_deref() == Some(terminal_rule.as_str()));
        harness.service.media("pause".into()).await.unwrap();
        harness.input.lock().unwrap().context = code;
        harness.wait(|s| {
            !s.status.manual_override && s.status.active_rule.as_deref() == Some(code_rule.as_str())
        });
        assert_eq!(
            harness.input.lock().unwrap().calls,
            ["pause", "play:resume"]
        );
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn transport_preserves_playlist_ownership_and_rejects_old_track_seek() {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules.truncate(1);
        settings.rules[0].action = Action::Play {
            track_label: None,
            playlist: Some("spotify:playlist:1234567890123456789012".into()),
        };
        let harness = Harness::new(settings);
        harness.wait(|_| harness.input.lock().unwrap().calls.len() == 1);
        {
            let mut input = harness.input.lock().unwrap();
            let player = input.player.as_mut().unwrap();
            player.track_id = "track-a".into();
            player.duration = Some(180.0);
            player.position = Some(5.0);
            player.can_seek = true;
            player.can_next = true;
        }
        let request = |action| TransportRequest {
            player_id: "com.spotify.client".into(),
            action,
        };
        harness
            .service
            .transport(request(TransportAction::Seek {
                position: 60.0,
                track_id: "track-a".into(),
            }))
            .await
            .unwrap();
        assert_eq!(
            harness
                .service
                .get()
                .unwrap()
                .status
                .player
                .unwrap()
                .position,
            Some(60.0),
            "successful seek publishes fresh position before acknowledging the UI"
        );
        harness
            .service
            .transport(request(TransportAction::Next))
            .await
            .unwrap();
        harness.wait(|s| {
            s.status
                .player
                .as_ref()
                .is_some_and(|p| p.track_id == "track-b")
        });
        assert!(harness
            .service
            .transport(request(TransportAction::Seek {
                position: 20.0,
                track_id: "track-a".into()
            }))
            .await
            .is_err());
        harness.service.observe_media();
        harness.wait(|_| true);
        let calls = harness.input.lock().unwrap().calls.clone();
        assert_eq!(calls.iter().filter(|s| s.starts_with("play:")).count(), 1);
        assert_eq!(&calls[1..], ["seek", "skip"]);
        harness.service.media("pause".into()).await.unwrap();
        harness.wait(|s| s.status.manual_override);
        harness
            .service
            .transport(request(TransportAction::Seek {
                position: 30.0,
                track_id: "track-b".into(),
            }))
            .await
            .unwrap();
        harness.wait(|s| {
            s.status
                .player
                .as_ref()
                .is_some_and(|p| p.position == Some(30.0))
        });
        assert_eq!(
            harness
                .input
                .lock()
                .unwrap()
                .player
                .as_ref()
                .unwrap()
                .playing,
            Some(false)
        );
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn a_chosen_song_replaces_the_rule_music_and_survives_pause_and_resume() {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules.truncate(1);
        settings.rules[0].action = Action::Play {
            track_label: None,
            playlist: Some("spotify:playlist:1234567890123456789012".into()),
        };
        let harness = Harness::new(settings);
        harness.wait(|_| harness.input.lock().unwrap().calls.len() == 1);
        for rejected in [
            "https://example.org/track",
            "https://music.youtube.com/watch?v=a12345678_-",
        ] {
            assert!(harness.service.play_target(pick(rejected)).await.is_err());
        }
        harness
            .service
            .play_target(pick(
                "https://open.spotify.com/track/4LhgwcTWwJQc6DFTkLXVEc?si=x",
            ))
            .await
            .unwrap();
        harness.service.media("pause".into()).await.unwrap();
        harness.service.media("play".into()).await.unwrap();
        // The gate evaluates the unchanged rule again after its settle delay.
        let deadline = Instant::now() + Duration::from_millis(1600);
        while Instant::now() < deadline {
            harness.wait(|_| true);
        }
        assert_eq!(
            harness.input.lock().unwrap().calls[1..],
            [
                "play:spotify:track:4LhgwcTWwJQc6DFTkLXVEc",
                "pause",
                "play:resume"
            ]
        );
        harness
            .service
            .media("resumeAutomation".into())
            .await
            .unwrap();
        harness.wait(|_| {
            harness.input.lock().unwrap().calls.last().unwrap()
                == "play:spotify:playlist:1234567890123456789012"
        });
        harness
            .input
            .lock()
            .unwrap()
            .player
            .as_mut()
            .unwrap()
            .can_open_uri = false;
        assert!(harness
            .service
            .play_target(pick("spotify:track:4LhgwcTWwJQc6DFTkLXVEc"))
            .await
            .is_err());
        harness.service.stop().await;
    }

    const LIST: &str = "spotify:playlist:37i9dQZF1DWZeKCadgRdKQ";
    fn keep_harness(playing: bool) -> Harness {
        let harness = Harness::new(Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            rules: vec![],
            ..Settings::default()
        });
        let mut input = harness.input.lock().unwrap();
        let player = input.player.as_mut().unwrap();
        player.playing = Some(playing);
        player.track = "Song".into();
        player.track_id = SONG.into();
        player.can_queue = true;
        drop(input);
        harness
    }
    fn target(settings: &Settings) -> Option<&str> {
        match &settings.rules.first()?.action {
            Action::Play { playlist, .. } => playlist.as_deref(),
            Action::Pause => None,
        }
    }

    #[tokio::test]
    async fn keeping_the_current_song_saves_a_rule_without_restarting_it() {
        let harness = keep_harness(true);
        harness.wait(|s| s.status.keep.as_ref().is_some_and(|k| !k.kept));
        let kept = harness.service.keep_here().await.unwrap();
        assert_eq!(kept.app, "Code");
        let saved = Store::new(harness.directory.path()).load().unwrap();
        assert_eq!(target(&saved), Some(SONG));
        // Settled, shown as kept, and the player was never touched.
        harness.wait(|s| {
            s.status.keep.as_ref().is_some_and(|k| k.kept)
                && s.status.activity.iter().any(|a| a.playback.is_some())
        });
        assert!(harness.input.lock().unwrap().calls.is_empty());

        // The rule really owns the song: it returns after other music elsewhere.
        harness.input.lock().unwrap().context = finder();
        harness.wait(|s| s.status.active_rule.is_none());
        thread::sleep(Duration::from_millis(1500));
        {
            let mut input = harness.input.lock().unwrap();
            input.player.as_mut().unwrap().track_id = "spotify:track:other".into();
            input.context = Context {
                app: "Code".into(),
                app_id: "com.microsoft.VSCode".into(),
                ..Context::default()
            };
        }
        harness.wait(|_| !harness.input.lock().unwrap().calls.is_empty());
        assert_eq!(
            harness.input.lock().unwrap().calls,
            [format!("play:{SONG}")]
        );
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn keeping_a_chosen_list_can_be_undone_and_goes_on_playing() {
        let harness = keep_harness(true);
        harness.service.play_target(pick(LIST)).await.unwrap();
        // The list, not the song it happens to be at.
        harness.service.keep_here().await.unwrap();
        assert_eq!(target(&harness.service.get().unwrap().settings), Some(LIST));
        harness.wait(|s| s.status.keep.as_ref().is_some_and(|k| k.kept));
        harness.service.undo_keep().await.unwrap();
        assert!(harness.service.undo_keep().await.is_err());
        let settings = Store::new(harness.directory.path()).load().unwrap();
        assert!(settings.rules.is_empty());
        let after = harness.wait(|s| s.status.keep.as_ref().is_some_and(|k| !k.kept));
        assert_eq!(after.status.keep.unwrap().music.url, LIST);
        assert_eq!(
            harness.input.lock().unwrap().calls,
            [format!("play:{LIST}")]
        );
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn keeping_paused_music_does_not_start_it() {
        let harness = keep_harness(false);
        harness.service.keep_here().await.unwrap();
        harness.wait(|s| s.status.activity.iter().any(|a| a.playback.is_some()));
        assert!(harness.input.lock().unwrap().calls.is_empty());
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn nothing_is_kept_while_automation_is_off() {
        let harness = keep_harness(true);
        let off = QuickChange::Enabled { enabled: false };
        harness.service.quick_change(off).await.unwrap();
        assert!(harness.service.keep_here().await.is_err());
        assert!(harness.service.get().unwrap().settings.rules.is_empty());
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn repeat_and_shuffle_need_a_player_that_reports_them() {
        let harness = keep_harness(true);
        let request = |action| TransportRequest {
            player_id: "com.spotify.client".into(),
            action,
        };
        let shuffle = request(TransportAction::Shuffle { on: true });
        let repeat = |mode| request(TransportAction::Repeat { mode });
        let (all, one) = (repeat(Repeat::All), repeat(Repeat::One));
        assert!(harness.service.transport(shuffle.clone()).await.is_err());
        assert!(harness.service.transport(all.clone()).await.is_err());
        {
            let mut input = harness.input.lock().unwrap();
            let player = input.player.as_mut().unwrap();
            player.shuffle = Some(false);
            player.repeat = Some(Repeat::Off);
        }
        harness.service.transport(shuffle).await.unwrap();
        harness.service.transport(all).await.unwrap();
        // This player cannot say that one song repeats.
        assert!(harness.service.transport(one).await.is_err());
        let calls = harness.input.lock().unwrap().calls.clone();
        assert_eq!(calls, ["shuffle:true", "repeat:All"]);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn the_library_belongs_to_the_selected_player_and_plays_nothing() {
        let harness = keep_harness(true);
        let library = harness.service.collection().await.unwrap();
        assert_eq!(library[0].title, "com.spotify.client");
        assert!(harness.input.lock().unwrap().calls.is_empty());
        harness.input.lock().unwrap().player = None;
        assert!(harness.service.collection().await.is_err());
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn the_queue_suggestions_and_lyrics_are_read_from_the_player_on_screen_only() {
        let harness = keep_harness(true);
        let service = &harness.service;
        let player = "com.spotify.client".to_string();
        let songs = service.upcoming(player.clone()).await.unwrap();
        assert_eq!(songs[0].title, player);
        let songs = service.suggestions(player.clone(), true).await.unwrap();
        assert_eq!(songs[0].title, player);
        assert!(service.suggestions("other".into(), false).await.is_err());
        // The song on screen, even when the next one has started meanwhile.
        let lyrics = service.lyrics(player, "shown".into()).await.unwrap();
        assert_eq!(lyrics.text, "shown");
        assert!(service.upcoming("other".into()).await.is_err());
        assert!(service.lyrics("other".into(), SONG.into()).await.is_err());
        assert!(harness.input.lock().unwrap().calls.is_empty());
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn queue_changes_reach_only_the_player_on_screen() {
        let harness = keep_harness(true);
        let request = |player: &str, entry: &str, edit| QueueEditRequest {
            player_id: player.into(),
            entry: entry.into(),
            edit,
        };
        let service = &harness.service;
        let spotify = "com.spotify.client";
        let after = |entry: &str| QueueEdit::Move {
            after: Some(entry.into()),
        };
        for refused in [
            request("other", "a", QueueEdit::Remove),
            request(spotify, "", QueueEdit::Remove),
            request(spotify, "a", after("a")),
            request(spotify, "a", after("")),
        ] {
            assert!(service.edit_queue(refused).await.is_err());
        }
        assert!(harness.input.lock().unwrap().calls.is_empty());
        for edit in [after("b"), QueueEdit::Remove] {
            let edit = request(spotify, "a", edit);
            service.edit_queue(edit).await.unwrap();
        }
        let jump = request(spotify, "a", QueueEdit::Play);
        service.edit_queue(jump).await.unwrap();
        // The new song is on screen before the notch hears that the jump is done.
        let shown = service.get().unwrap().status.player.unwrap();
        assert_eq!(shown.track_id, "a");
        let calls = harness.input.lock().unwrap().calls.clone();
        assert_eq!(calls.len(), 3);
        assert!(calls.iter().all(|call| call.starts_with("edit:a:")));
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn a_song_is_saved_even_after_the_next_one_starts() {
        let harness = keep_harness(true);
        let player = "com.spotify.client".to_string();
        let lists = harness.service.playlists(player.clone(), SONG.into());
        assert_eq!(lists.await.unwrap()[0].title, "Study");
        harness
            .input
            .lock()
            .unwrap()
            .player
            .as_mut()
            .unwrap()
            .track_id = "next".into();
        let save = |player_id: &str| SaveRequest {
            player_id: player_id.into(),
            track_id: SONG.into(),
            playlist: "list".into(),
        };
        let service = &harness.service;
        service.save_to_playlist(save(&player)).await.unwrap();
        assert!(service.save_to_playlist(save("other")).await.is_err());
        assert!(service
            .playlists("other".into(), SONG.into())
            .await
            .is_err());
        assert_eq!(
            harness.input.lock().unwrap().calls,
            [format!("save:{SONG}:list")]
        );
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn queue_and_like_reach_only_the_track_and_service_the_user_saw() {
        let harness = keep_harness(true);
        harness.service.queue(SONG.into()).await.unwrap();
        let other = "https://music.youtube.com/watch?v=LkoXilp7FPY";
        assert!(harness.service.queue(other.into()).await.is_err());
        let like = |track: &str| LikeRequest {
            player_id: "com.spotify.client".into(),
            track_id: track.into(),
            liked: true,
        };
        assert!(harness.service.like(like("old")).await.is_err());
        harness.service.like(like(SONG)).await.unwrap();
        harness.wait(|s| {
            s.status
                .player
                .as_ref()
                .is_some_and(|p| p.liked == Some(true))
        });
        harness
            .input
            .lock()
            .unwrap()
            .player
            .as_mut()
            .unwrap()
            .can_queue = false;
        assert!(harness.service.queue(SONG.into()).await.is_err());
        assert_eq!(
            harness.input.lock().unwrap().calls,
            [format!("queue:{SONG}"), format!("like:{SONG}:true")]
        );
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn presentation_changes_persist_without_cancelling_or_restarting_music() {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules.truncate(1);
        settings.rules[0].name = "Özel çalışma listem".into();
        settings.rules[0].action = Action::Play {
            track_label: None,
            playlist: Some("spotify:playlist:1234567890123456789012".into()),
        };
        let harness = Harness::new(settings);
        harness.wait(|_| harness.input.lock().unwrap().calls.len() == 1);
        let generation = harness.service.cancel.load(Ordering::SeqCst);
        for language in [Language::Tr, Language::En] {
            let saved = harness
                .service
                .quick_change(QuickChange::Language { language })
                .await
                .unwrap();
            assert_eq!(saved.language, language);
            assert_eq!(saved.rules[0].name, "Özel çalışma listem");
            assert_eq!(Store::new(harness.directory.path()).load().unwrap(), saved);
            harness.service.refresh();
            harness.wait(|s| s.settings.language == language && s.status.active_rule.is_some());
            assert_eq!(harness.service.cancel.load(Ordering::SeqCst), generation);
            assert_eq!(harness.input.lock().unwrap().calls.len(), 1);
        }
        let saved = harness
            .service
            .quick_change(QuickChange::OnboardingDone)
            .await
            .unwrap();
        assert!(saved.onboarding_done);
        assert_eq!(Store::new(harness.directory.path()).load().unwrap(), saved);
        harness.service.refresh();
        harness.wait(|s| s.settings.onboarding_done && s.status.active_rule.is_some());
        assert_eq!(harness.service.cancel.load(Ordering::SeqCst), generation);
        assert_eq!(harness.input.lock().unwrap().calls.len(), 1);
        for enabled in [false, true] {
            let saved = harness
                .service
                .quick_change(QuickChange::Notch { enabled })
                .await
                .unwrap();
            assert_eq!(saved.notch_enabled, enabled);
            assert_eq!(Store::new(harness.directory.path()).load().unwrap(), saved);
            harness.service.observe_compact();
            harness.wait(|s| s.settings.notch_enabled == enabled);
            assert_eq!(harness.service.cancel.load(Ordering::SeqCst), generation);
            assert_eq!(harness.input.lock().unwrap().calls.len(), 1);
        }
        for enabled in [false, true] {
            let saved = harness
                .service
                .quick_change(QuickChange::NotchNowPlaying { enabled })
                .await
                .unwrap();
            assert_eq!(saved.notch_now_playing, enabled);
            assert!(saved.notch_enabled);
            assert_eq!(Store::new(harness.directory.path()).load().unwrap(), saved);
            harness.service.observe_compact();
            harness.wait(|s| s.settings.notch_now_playing == enabled);
            assert_eq!(harness.service.cancel.load(Ordering::SeqCst), generation);
            assert_eq!(harness.input.lock().unwrap().calls.len(), 1);
        }
        for enabled in [true, false] {
            let saved = harness
                .service
                .quick_change(QuickChange::NotchLiveAudio { enabled })
                .await
                .unwrap();
            assert_eq!(saved.notch_live_audio, enabled);
            let browser = enabled.then_some(NotchBrowser::Chrome);
            let saved = harness
                .service
                .quick_change(QuickChange::NotchBrowser { browser })
                .await
                .unwrap();
            assert_eq!(saved.notch_browser, browser);
            assert_eq!(Store::new(harness.directory.path()).load().unwrap(), saved);
            harness.wait(|s| s.settings.notch_live_audio == enabled);
            assert_eq!(harness.service.cancel.load(Ordering::SeqCst), generation);
            assert_eq!(harness.input.lock().unwrap().calls.len(), 1);
        }
        for enabled in [false, true] {
            let saved = harness
                .service
                .quick_change(QuickChange::NotchFullscreen { enabled })
                .await
                .unwrap();
            assert_eq!(saved.notch_fullscreen, enabled);
            assert_eq!(Store::new(harness.directory.path()).load().unwrap(), saved);
            harness.wait(|s| s.settings.notch_fullscreen == enabled);
            assert_eq!(harness.service.cancel.load(Ordering::SeqCst), generation);
            assert_eq!(harness.input.lock().unwrap().calls.len(), 1);
        }
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn quick_switches_preserve_other_settings_and_reject_deleted_rules() {
        let harness = Harness::new(Settings::default());
        harness.wait(|_| true);
        let original = harness.service.get().unwrap().settings;
        let id = original.rules[0].id.clone();
        let (disabled, rule) = tokio::join!(
            harness
                .service
                .quick_change(QuickChange::Enabled { enabled: false }),
            harness
                .service
                .quick_change(QuickChange::Rule { id, enabled: false }),
        );
        disabled.unwrap();
        rule.unwrap();
        let snapshot = harness.service.get().unwrap();
        assert!(!snapshot.settings.enabled);
        assert!(!snapshot.settings.rules[0].enabled);
        assert_eq!(snapshot.settings.rules[1..], original.rules[1..]);
        assert_eq!(snapshot.settings.target_player, original.target_player);
        assert_eq!(
            Store::new(harness.directory.path()).load().unwrap(),
            snapshot.settings
        );
        assert!(harness
            .service
            .quick_change(QuickChange::Rule {
                id: "deleted".into(),
                enabled: true
            })
            .await
            .is_err());
        assert_eq!(harness.service.get().unwrap().settings, snapshot.settings);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn opening_panel_and_switching_unrelated_rule_does_not_restart_playlist() {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules.truncate(2);
        settings.rules[0].action = Action::Play {
            track_label: None,
            playlist: Some("spotify:playlist:1234567890123456789012".into()),
        };
        let rule = settings.rules[0].id.clone();
        let unrelated = settings.rules[1].id.clone();
        let harness = Harness::new(settings);
        harness.wait(|_| harness.input.lock().unwrap().calls.len() == 1);
        harness.input.lock().unwrap().context = Context {
            app: "Deskody".into(),
            app_id: "dev.musicoptimizer.desktop".into(),
            ..Context::default()
        };
        harness.service.refresh();
        harness.wait(|s| s.status.active_rule.as_deref() == Some(&rule));
        harness
            .service
            .quick_change(QuickChange::Rule {
                id: unrelated,
                enabled: false,
            })
            .await
            .unwrap();
        harness.wait(|s| !s.settings.rules[1].enabled && s.status.context.app == "Code");
        harness.wait(|_| true);
        assert_eq!(harness.input.lock().unwrap().calls.len(), 1);
        harness.service.media("pause".into()).await.unwrap();
        harness.wait(|s| s.status.manual_override);
        harness.service.refresh();
        harness.wait(|s| s.status.manual_override);
        assert_eq!(harness.input.lock().unwrap().calls.last().unwrap(), "pause");
        harness
            .service
            .quick_change(QuickChange::Rule {
                id: rule,
                enabled: false,
            })
            .await
            .unwrap();
        harness.wait(|s| s.status.active_rule.is_none());
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn saved_code_pause_and_terminal_play_reach_the_selected_player() {
        // The user's persisted configuration: Spotify selected in the system picker,
        // a VS Code pause rule, and the normal Code/Linux play rule also enabled.
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules[0].action = Action::Pause;
        settings.rules[0].priority = 100;
        let pause_id = settings.rules[0].id.clone();
        let terminal_id = settings.rules[1].id.clone();
        let harness = Harness::new(settings);
        harness.wait(|s| {
            s.status.active_rule.as_deref() == Some(&pause_id) && s.status.error.is_none()
        });
        assert_eq!(harness.input.lock().unwrap().calls, ["pause"]);
        harness.input.lock().unwrap().context = Context {
            app: "Terminal".into(),
            app_id: "com.apple.Terminal".into(),
            ..Context::default()
        };
        harness.wait(|s| {
            s.status.active_rule.as_deref() == Some(&terminal_id)
                && harness.input.lock().unwrap().calls.len() == 2
        });
        assert_eq!(
            harness.input.lock().unwrap().calls,
            ["pause", "play:resume"]
        );
        // Valid browser audio interrupts the play rule at the next poll.
        harness.input.lock().unwrap().context = Context {
            app: "Chrome".into(),
            url: Some("https://youtube.com/watch?v=test".into()),
            is_browser: true,
            browser_audio: Some(true),
            ..Context::default()
        };
        harness
            .wait(|s| s.status.media_interrupted && harness.input.lock().unwrap().calls.len() == 3);
        assert_eq!(harness.input.lock().unwrap().calls.last().unwrap(), "pause");
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn media_protection_returns_to_the_same_track_without_a_work_rule() {
        let settings = Settings {
            provider: Provider::System,
            target_player: "browser:music.youtube.com".into(),
            rules: vec![],
            ..Settings::default()
        };
        let harness = Harness::new(settings);
        {
            let mut input = harness.input.lock().unwrap();
            input.player.as_mut().unwrap().track_id = "track-a".into();
            input.context.browser_audio = Some(true);
        }
        harness
            .wait(|s| s.status.media_interrupted && harness.input.lock().unwrap().calls.len() == 1);
        harness.input.lock().unwrap().context.browser_audio = Some(false);
        harness.wait(|s| {
            !s.status.media_interrupted && harness.input.lock().unwrap().calls.len() == 2
        });
        assert_eq!(
            harness.input.lock().unwrap().calls,
            ["pause", "play:resume"]
        );

        harness.input.lock().unwrap().context.call_audio = true;
        harness.wait(|s| {
            s.status.media_interrupted
                && s.status.decision == "Arama sesi algılandı"
                && harness.input.lock().unwrap().calls.len() == 3
        });
        harness.service.media("play".into()).await.unwrap();
        harness.wait(|s| {
            s.status.context.call_audio
                && !s.status.media_interrupted
                && s.status
                    .player
                    .as_ref()
                    .is_some_and(|p| p.playing == Some(true))
        });
        harness.wait(|s| s.status.context.call_audio && !s.status.media_interrupted);
        assert_eq!(
            harness.input.lock().unwrap().calls,
            ["pause", "play:resume", "pause", "play:resume"]
        );
        harness.service.stop().await;
    }

    /// VS Code keeps the current music going; the screen locks and unlocks around it.
    fn lock_harness(pause_on_lock: bool) -> Harness {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            pause_on_lock,
            ..Settings::default()
        };
        settings.rules.truncate(1);
        let harness = Harness::new(settings);
        harness
            .input
            .lock()
            .unwrap()
            .player
            .as_mut()
            .unwrap()
            .track_id = "track-a".into();
        harness.wait(|s| s.status.active_rule.is_some());
        harness.settle();
        harness
    }
    fn lock_screen() -> Context {
        Context {
            app: "loginwindow".into(),
            app_id: "com.apple.loginwindow".into(),
            screen_locked: true,
            ..Context::default()
        }
    }
    impl Harness {
        fn show(&self, context: Context) {
            self.input.lock().unwrap().context = context;
            self.settle();
        }
        fn set_playing(&self, playing: bool) {
            self.input.lock().unwrap().player.as_mut().unwrap().playing = Some(playing);
            self.settle();
        }
        fn code(&self) -> Context {
            Context {
                app: "Code".into(),
                app_id: "com.microsoft.VSCode".into(),
                ..Context::default()
            }
        }
    }

    #[tokio::test]
    async fn locking_the_screen_pauses_and_unlocking_continues_the_same_track() {
        let harness = lock_harness(true);
        harness.show(lock_screen());
        assert_eq!(harness.calls(), ["pause"]);
        let status = harness.service.get().unwrap().status;
        assert_eq!(status.decision, "Ekran kilitli");
        // The lock screen is not an application the user works in.
        assert_eq!(status.context.app, "Code");
        assert_eq!(status.last_context.unwrap().app, "Code");
        harness.show(harness.code());
        assert_eq!(harness.calls(), ["pause", "play:resume"]);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn locking_the_screen_changes_nothing_unless_it_is_switched_on() {
        let harness = lock_harness(false);
        harness.show(lock_screen());
        harness.show(harness.code());
        assert_eq!(harness.calls(), [""; 0]);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn music_paused_before_the_screen_locked_stays_paused() {
        for pause_on_lock in [true, false] {
            let harness = lock_harness(pause_on_lock);
            harness.set_playing(false);
            harness.show(lock_screen());
            harness.show(harness.code());
            assert_eq!(harness.calls(), [""; 0], "{pause_on_lock}");
            harness.service.stop().await;
        }
    }

    #[tokio::test]
    async fn music_the_user_starts_on_the_lock_screen_keeps_playing() {
        let harness = lock_harness(true);
        harness.show(lock_screen());
        harness.set_playing(true);
        assert_eq!(harness.calls(), ["pause"]);
        harness.show(harness.code());
        assert_eq!(harness.calls(), ["pause"]);
        // The next lock pauses again.
        harness.show(lock_screen());
        assert_eq!(harness.calls(), ["pause", "pause"]);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn the_lock_also_pauses_music_the_user_continued_during_a_call() {
        let harness = lock_harness(true);
        let call = Context {
            call_audio: true,
            ..harness.code()
        };
        harness.show(call.clone());
        harness.service.media("play".into()).await.unwrap();
        harness.settle();
        assert_eq!(harness.calls(), ["pause", "play:resume"]);
        harness.show(Context {
            call_audio: true,
            ..lock_screen()
        });
        assert_eq!(harness.calls(), ["pause", "play:resume", "pause"]);
        harness.show(call);
        assert_eq!(
            harness.calls(),
            ["pause", "play:resume", "pause", "play:resume"]
        );
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn a_locked_screen_without_a_player_is_not_an_interruption() {
        let harness = lock_harness(true);
        harness.input.lock().unwrap().player = None;
        harness.show(lock_screen());
        assert!(!harness.service.get().unwrap().status.media_interrupted);
        harness.service.stop().await;
    }

    const SONG: &str = "spotify:track:4LhgwcTWwJQc6DFTkLXVEc";
    fn claude() -> Context {
        Context {
            app: "Claude".into(),
            app_id: "com.anthropic.claudefordesktop".into(),
            ..Context::default()
        }
    }
    fn finder() -> Context {
        Context {
            app: "Finder".into(),
            app_id: "com.apple.finder".into(),
            ..Context::default()
        }
    }
    /// One rule that assigns a single song to Claude, starting in an unmatched app.
    fn song_harness() -> Harness {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules.truncate(1);
        settings.rules[0].matcher = Matcher::App("Claude".into());
        settings.rules[0].action = Action::Play {
            track_label: None,
            playlist: Some(SONG.into()),
        };
        let harness = Harness::new(settings);
        {
            let mut input = harness.input.lock().unwrap();
            input.context = finder();
            input.player.as_mut().unwrap().track_id = "spotify:track:own".into();
        }
        harness
    }
    impl Harness {
        fn enter(&self, context: Context) {
            self.input.lock().unwrap().context = context.clone();
            self.wait(|s| s.status.context.app == context.app);
        }
        fn settle(&self) {
            thread::sleep(Duration::from_millis(1600));
            while self.events.try_recv().is_ok() {}
        }
        fn calls(&self) -> Vec<String> {
            self.input.lock().unwrap().calls.clone()
        }
    }

    #[tokio::test]
    async fn a_new_rule_plays_its_song_after_an_interruption_that_started_elsewhere() {
        let harness = song_harness();
        // A video in an unmatched app while the player is already paused.
        {
            let mut input = harness.input.lock().unwrap();
            input.player.as_mut().unwrap().playing = Some(false);
            input.context.browser_audio = Some(true);
        }
        harness.wait(|s| s.status.media_interrupted);
        harness.settle();
        harness.enter(claude());
        harness.settle();
        assert_eq!(harness.calls(), [format!("play:{SONG}")]);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn switching_apps_starts_the_song_once_the_settle_delay_ends() {
        let harness = song_harness();
        let mut settings = harness.service.get().unwrap().settings;
        settings.poll_ms = 10000;
        harness.service.save(settings).await.unwrap();
        harness.settle();
        let start = Instant::now();
        harness.input.lock().unwrap().context = claude();
        harness.service.context_changed();
        harness.wait(|_| !harness.calls().is_empty());
        let elapsed = start.elapsed();
        assert!(elapsed >= Duration::from_millis(500), "{elapsed:?}");
        assert!(elapsed < Duration::from_millis(1500), "{elapsed:?}");
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn a_brief_sound_before_the_rule_settles_does_not_drop_its_song() {
        let harness = song_harness();
        harness
            .input
            .lock()
            .unwrap()
            .player
            .as_mut()
            .unwrap()
            .playing = Some(false);
        harness.enter(claude());
        harness.input.lock().unwrap().context.other_audio = Some(true);
        harness.wait(|s| s.status.media_interrupted);
        harness.input.lock().unwrap().context.other_audio = Some(false);
        harness.wait(|s| !s.status.media_interrupted);
        harness.settle();
        assert_eq!(harness.calls(), [format!("play:{SONG}")]);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn returning_to_a_song_rule_replaces_other_music_but_never_restarts_its_own_song() {
        let harness = song_harness();
        let play = format!("play:{SONG}");
        let track = |id: &str| {
            harness
                .input
                .lock()
                .unwrap()
                .player
                .as_mut()
                .unwrap()
                .track_id = id.into();
        };
        harness.enter(claude());
        harness.settle();
        track(SONG);
        assert_eq!(harness.calls(), std::slice::from_ref(&play));
        // The song is still playing on return.
        harness.enter(finder());
        harness.settle();
        harness.enter(claude());
        harness.settle();
        assert_eq!(harness.calls(), std::slice::from_ref(&play));
        // Refreshing in place keeps whatever plays now.
        track("spotify:track:own");
        harness.service.refresh();
        harness.settle();
        assert_eq!(harness.calls(), std::slice::from_ref(&play));
        // The listener chose something else before coming back.
        harness.enter(finder());
        harness.settle();
        harness.enter(claude());
        harness.settle();
        assert_eq!(harness.calls(), [play.clone(), play]);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn saving_a_rule_applies_it_without_restart_and_does_not_reopen_each_poll() {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "com.spotify.client".into(),
            ..Settings::default()
        };
        settings.rules.truncate(1);
        settings.rules[0].action = Action::Play {
            track_label: None,
            playlist: Some("spotify:playlist:1234567890123456789012".into()),
        };
        let harness = Harness::new(settings);
        harness.wait(|_| harness.input.lock().unwrap().calls.len() == 1);
        harness.wait(|_| true);
        assert_eq!(
            harness.input.lock().unwrap().calls,
            ["play:spotify:playlist:1234567890123456789012"]
        );
        let mut next = harness.service.get().unwrap().settings;
        next.rules[0].action = Action::Pause;
        harness.service.save(next.clone()).await.unwrap();
        harness.wait(|s| s.settings == next && harness.input.lock().unwrap().calls.len() == 2);
        assert_eq!(harness.input.lock().unwrap().calls.last().unwrap(), "pause");
        next.rules[0].action = Action::Play {
            playlist: None,
            track_label: None,
        };
        harness.service.save(next.clone()).await.unwrap();
        harness.wait(|s| s.settings == next && harness.input.lock().unwrap().calls.len() == 3);
        assert_eq!(
            harness.input.lock().unwrap().calls.last().unwrap(),
            "play:resume"
        );
        assert_eq!(Store::new(harness.directory.path()).load().unwrap(), next);
        harness.service.stop().await;
    }

    #[tokio::test]
    async fn youtube_music_pdf_rule_recovers_when_the_selected_player_reconnects() {
        let mut settings = Settings {
            provider: Provider::System,
            target_player: "browser:music.youtube.com".into(),
            ..Settings::default()
        };
        settings
            .rules
            .retain(|r| matches!(r.matcher, Matcher::FileExtension(_)));
        let target =
            "https://music.youtube.com/watch?v=LkoXilp7FPY&list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg";
        settings.rules[0].action = Action::Play {
            track_label: None,
            playlist: Some(target.into()),
        };
        let harness = Harness::new(settings);
        let mut player = harness.input.lock().unwrap().player.take().unwrap();
        player.playing = Some(false);
        harness.input.lock().unwrap().context = Context {
            app: "Preview".into(),
            document: Some("file:///tmp/lecture.pdf".into()),
            ..Context::default()
        };
        harness.wait(|s| {
            s.status
                .error
                .as_ref()
                .is_some_and(|e| e.contains("Seçili oynatıcı bulunamadı"))
        });
        harness.input.lock().unwrap().player = Some(player);
        harness
            .wait(|s| s.status.error.is_none() && !harness.input.lock().unwrap().calls.is_empty());
        assert_eq!(
            harness.input.lock().unwrap().calls,
            [format!("play:{target}")]
        );
        harness.service.stop().await;
    }
}
