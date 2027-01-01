use crate::{
    model::Settings,
    runtime::{QuickChange, Service, Snapshot},
};
use std::sync::atomic::AtomicU64;
#[cfg(not(target_os = "macos"))]
use std::time::{Duration, Instant};
#[cfg(not(target_os = "macos"))]
use tauri::tray::{MouseButton, MouseButtonState, TrayIconEvent};
use tauri::{
    menu::{Menu, MenuItem},
    tray::TrayIconBuilder,
    Emitter, Manager, State,
};

struct LocalizedMenu {
    items: Vec<(&'static str, MenuItem<tauri::Wry>)>,
    language: std::sync::Mutex<crate::model::Language>,
}
impl LocalizedMenu {
    fn update(&self, language: crate::model::Language) {
        let Ok(mut current) = self.language.lock() else {
            return;
        };
        if *current == language {
            return;
        }
        for (title, item) in &self.items {
            let _ = item.set_text(crate::i18n::text(language, title));
        }
        *current = language;
    }
}

#[cfg(not(target_os = "macos"))]
#[derive(Default)]
struct PanelState(std::sync::Mutex<Option<Instant>>);

#[cfg(target_os = "macos")]
mod mac_menu {
    use super::*;
    use std::{
        ffi::{c_char, c_void, CStr, CString},
        sync::OnceLock,
    };
    static APP: OnceLock<tauri::AppHandle> = OnceLock::new();
    unsafe extern "C" {
        pub fn deskody_menu_create(
            item: *mut c_void,
            callback: unsafe extern "C" fn(*const c_char, *const c_char, bool),
        ) -> bool;
        pub fn deskody_menu_hide();
        pub fn deskody_menu_destroy();
        fn deskody_menu_snapshot(json: *const c_char);
        fn deskody_menu_result(error: *const c_char);
        fn deskody_menu_search(json: *const c_char);
        fn deskody_menu_kept(message: *const c_char);
        fn deskody_menu_drawer(json: *const c_char);
        fn deskody_menu_suggestions(json: *const c_char);
        pub fn deskody_notch_create(
            callback: unsafe extern "C" fn(*const c_char, *const c_char, bool),
        ) -> bool;
        pub fn deskody_notch_destroy();
        pub fn deskody_notch_hide();
        fn deskody_notch_snapshot(json: *const c_char);
        fn deskody_notch_result(error: *const c_char);
        fn deskody_notch_search(json: *const c_char);
        fn deskody_notch_kept(message: *const c_char);
        fn deskody_notch_drawer(json: *const c_char);
        fn deskody_notch_suggestions(json: *const c_char);
        pub fn mo_observe_activation(changed: unsafe extern "C" fn());
    }
    pub unsafe extern "C" fn application_activated() {
        if let Some(app) = APP.get() {
            app.state::<Service>().context_changed();
        }
    }
    pub fn initialize(app: &tauri::AppHandle) {
        let _ = APP.set(app.clone());
    }
    pub fn publish(snapshot: &Snapshot) {
        let mut payload = serde_json::to_value(snapshot).unwrap_or_default();
        // Names the catalogue the notch can search; absent when there is none.
        payload["searchSource"] = match crate::search::source(&snapshot.settings) {
            Some(crate::search::Source::Spotify) => "Spotify".into(),
            Some(crate::search::Source::YoutubeMusic) => "YouTube Music".into(),
            None => serde_json::Value::Null,
        };
        // The Web API connection does not ask for access to the library.
        payload["hasCollection"] = (payload["searchSource"].is_string()
            && !(snapshot.settings.provider == crate::model::Provider::Spotify
                && snapshot.settings.spotify_web))
            .into();
        let player = snapshot.status.player.as_ref();
        payload["hasUpcoming"] = player.is_some_and(|p| p.has_upcoming()).into();
        // A suggestion plays like a search result, so it needs the same source.
        payload["hasSuggestions"] = (payload["searchSource"].is_string()
            && player.is_some_and(|p| p.has_suggestions()))
        .into();
        payload["hasLyrics"] = player.is_some_and(|p| p.has_lyrics()).into();
        if let Some(library) = APP
            .get()
            .and_then(|app| app.try_state::<crate::library::Library>())
        {
            payload["library"] =
                serde_json::to_value(library.visible(&snapshot.settings)).unwrap_or_default();
        }
        payload["update"] = APP
            .get()
            .and_then(|app| app.try_state::<crate::updates::Updates>())
            .and_then(|updates| updates.get().version)
            .map(|version| {
                crate::i18n::text(
                    snapshot.settings.language,
                    &format!("Deskody {version} sürümüne güncelle"),
                )
            })
            .into();
        payload["translations"] =
            serde_json::to_value(crate::i18n::catalogue()).unwrap_or_default();
        if let Some(error) = snapshot.status.error.as_ref() {
            payload["status"]["error"] =
                crate::i18n::text(snapshot.settings.language, error).into();
        }
        if let Some(json) = serde_json::to_string(&payload)
            .ok()
            .and_then(|s| CString::new(s).ok())
        {
            unsafe {
                deskody_menu_snapshot(json.as_ptr());
                deskody_notch_snapshot(json.as_ptr());
            }
        }
    }
    fn item(payload: &str) -> crate::model::Result<crate::model::MusicItem> {
        serde_json::from_str::<crate::model::MusicItem>(payload)
            .map_err(|_| crate::model::err("Geçersiz medya komutu"))?
            .checked()
    }
    /// Starting the music matters more than remembering it.
    async fn play_target(app: &tauri::AppHandle, payload: &str) -> crate::model::Result<()> {
        let item = item(payload)?;
        app.state::<Service>().play_target(item.clone()).await?;
        if let Err(error) = app.state::<crate::library::Library>().played(item) {
            eprintln!("Son çalınanlar: {error}");
        }
        Ok(())
    }
    /// Saves the rule and shows what it does, with a way back.
    async fn keep_here(from: Surface, service: &Service) -> crate::model::Result<()> {
        let kept = service.keep_here().await?;
        let message = format!("{} açılınca çalacak: {}", kept.app, kept.music);
        let language = service.get()?.settings.language;
        let message = crate::i18n::text(language, &message).replace('\0', "");
        if let Ok(message) = CString::new(message) {
            let kept = if from == Surface::Menu {
                deskody_menu_kept
            } else {
                deskody_notch_kept
            };
            unsafe { kept(message.as_ptr()) };
        }
        Ok(())
    }
    #[derive(serde::Deserialize)]
    struct NotchSearch {
        request: u64,
        kind: crate::search::Kind,
        query: String,
    }
    /// Which of the two asked. Both count their own questions, so an answer must never
    /// reach the other one.
    #[derive(Clone, Copy, PartialEq)]
    enum Surface {
        Menu,
        Notch,
    }
    impl Surface {
        fn send(
            self,
            payload: serde_json::Value,
            menu: unsafe extern "C" fn(*const c_char),
            notch: unsafe extern "C" fn(*const c_char),
        ) {
            if let Ok(json) = CString::new(payload.to_string()) {
                let send = if self == Self::Menu { menu } else { notch };
                unsafe { send(json.as_ptr()) };
            }
        }
        fn search(self, payload: serde_json::Value) {
            self.send(payload, deskody_menu_search, deskody_notch_search);
        }
        fn drawer(self, payload: serde_json::Value) {
            self.send(payload, deskody_menu_drawer, deskody_notch_drawer);
        }
        fn suggestions(self, payload: serde_json::Value) {
            self.send(payload, deskody_menu_suggestions, deskody_notch_suggestions);
        }
        fn list_covers(self) -> &'static AtomicU64 {
            static MENU: AtomicU64 = AtomicU64::new(0);
            if self == Self::Menu {
                &MENU
            } else {
                &LIST_COVERS
            }
        }
        /// Suggestions stay beside any list.
        fn suggested_covers(self) -> &'static AtomicU64 {
            static MENU: AtomicU64 = AtomicU64::new(0);
            static NOTCH: AtomicU64 = AtomicU64::new(0);
            if self == Self::Menu {
                &MENU
            } else {
                &NOTCH
            }
        }
    }
    fn failure(service: &Service, request: u64, error: &str) -> serde_json::Value {
        let language = service
            .get()
            .map(|s| s.settings.language)
            .unwrap_or_default();
        serde_json::json!({ "request": request, "error": crate::i18n::text(language, error) })
    }
    /// Outside the command queue, like the main window's search. Never starts playback.
    async fn search(from: Surface, app: &tauri::AppHandle, payload: &str) {
        let Ok(NotchSearch {
            request,
            kind,
            query,
        }) = serde_json::from_str(payload)
        else {
            return;
        };
        let service = app.state::<Service>();
        let result = search_catalogue(
            &service,
            from.list_covers(),
            None,
            kind,
            query,
            move |cover| {
                from.search(serde_json::json!({
                    "request": request, "urls": cover.urls, "artwork": cover.artwork,
                }));
            },
        )
        .await;
        from.search(match result {
            Ok(tracks) => serde_json::json!({ "request": request, "tracks": tracks }),
            Err(error) => failure(&service, request, &error),
        });
    }
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct NotchMusic {
        request: u64,
        player_id: String,
        #[serde(default)]
        track_id: String,
        #[serde(default)]
        more: bool,
    }
    /// Answers through the search view, which shows the playlists.
    async fn playlists(from: Surface, service: &Service, payload: &str) {
        let Ok(asked) = serde_json::from_str::<NotchMusic>(payload) else {
            return;
        };
        let request = asked.request;
        from.search(
            match service.playlists(asked.player_id, asked.track_id).await {
                Ok(playlists) => serde_json::json!({ "request": request, "playlists": playlists }),
                Err(error) => failure(service, request, &error.to_string()),
            },
        );
    }
    /// The user's library at their music service. Text first, then each cover.
    async fn collection(from: Surface, service: &Service, payload: &str) {
        #[derive(serde::Deserialize)]
        struct Asked {
            request: u64,
        }
        let Ok(Asked { request }) = serde_json::from_str(payload) else {
            return;
        };
        let generation = next_covers(from.list_covers());
        match service.collection().await {
            Ok(items) => {
                from.search(serde_json::json!({ "request": request, "collection": items }));
                let covers = items.into_iter().map(|item| (item.url, item.cover));
                send_covers(
                    from.list_covers(),
                    generation,
                    covers.take(100),
                    move |cover| {
                        from.search(serde_json::json!({
                            "request": request, "urls": cover.urls, "artwork": cover.artwork,
                        }));
                    },
                );
            }
            Err(error) => from.search(failure(service, request, &error.to_string())),
        }
    }
    /// The songs that follow. Text first, then each cover.
    async fn upcoming(from: Surface, service: &Service, payload: &str) {
        let Ok(asked) = serde_json::from_str::<NotchMusic>(payload) else {
            return;
        };
        let request = asked.request;
        let generation = next_covers(from.list_covers());
        match service.upcoming(asked.player_id).await {
            Ok(songs) => {
                from.drawer(serde_json::json!({ "request": request, "upcoming": songs }));
                let covers = songs.into_iter().map(|song| (song.url, song.cover));
                send_covers(from.list_covers(), generation, covers, move |cover| {
                    from.drawer(serde_json::json!({
                        "request": request, "urls": cover.urls, "artwork": cover.artwork,
                    }));
                });
            }
            Err(error) => from.drawer(failure(service, request, &error.to_string())),
        }
    }
    /// Text first, then each cover. The notch shows an error only when the user asked.
    async fn suggestions(from: Surface, service: &Service, payload: &str) {
        let Ok(asked) = serde_json::from_str::<NotchMusic>(payload) else {
            return;
        };
        let request = asked.request;
        let generation = next_covers(from.suggested_covers());
        match service.suggestions(asked.player_id, asked.more).await {
            Ok(songs) => {
                from.suggestions(serde_json::json!({ "request": request, "songs": songs }));
                let covers = songs.into_iter().map(|song| (song.url, song.cover));
                send_covers(from.suggested_covers(), generation, covers, move |cover| {
                    from.suggestions(serde_json::json!({
                        "request": request, "urls": cover.urls, "artwork": cover.artwork,
                    }));
                });
            }
            Err(error) => from.suggestions(failure(service, request, &error.to_string())),
        }
    }
    async fn lyrics(from: Surface, service: &Service, payload: &str) {
        let Ok(asked) = serde_json::from_str::<NotchMusic>(payload) else {
            return;
        };
        let request = asked.request;
        from.drawer(
            match service.lyrics(asked.player_id, asked.track_id).await {
                Ok(lyrics) => serde_json::json!({ "request": request, "lyrics": lyrics }),
                Err(error) => failure(service, request, &error.to_string()),
            },
        );
    }
    pub unsafe extern "C" fn action(action: *const c_char, rule: *const c_char, enabled: bool) {
        unsafe {
            native_action(action, rule, enabled, Surface::Menu);
        }
    }
    pub unsafe extern "C" fn notch_action(
        action: *const c_char,
        rule: *const c_char,
        enabled: bool,
    ) {
        unsafe {
            native_action(action, rule, enabled, Surface::Notch);
        }
    }
    unsafe fn native_action(
        action: *const c_char,
        rule: *const c_char,
        enabled: bool,
        from: Surface,
    ) {
        if action.is_null() || rule.is_null() {
            return;
        }
        let Some(app) = APP.get().cloned() else {
            return;
        };
        // Native callback strings are valid for this call only; copy before spawning.
        let action = unsafe { CStr::from_ptr(action) }
            .to_string_lossy()
            .into_owned();
        let rule = unsafe { CStr::from_ptr(rule) }
            .to_string_lossy()
            .into_owned();
        if action == "open" {
            let handle = app.clone();
            let _ = app.run_on_main_thread(move || show(&handle));
            return;
        }
        if action == "update" {
            // The window shows the progress and guards settings that are not saved yet.
            let handle = app.clone();
            let _ = app.run_on_main_thread(move || show(&handle));
            let _ = app.emit("deskody://update-requested", ());
            return;
        }
        if action == "observe" {
            app.state::<Service>().observe_media();
            return;
        }
        if action == "observeCompact" {
            app.state::<Service>().observe_compact();
            return;
        }
        if action == "refresh" {
            app.state::<Service>().refresh();
            return;
        }
        tauri::async_runtime::spawn(async move {
            if action == "search" {
                search(from, &app, &rule).await;
                return;
            }
            let service = app.state::<Service>();
            if action == "playlists" {
                playlists(from, &service, &rule).await;
                return;
            }
            if action == "upcoming" {
                upcoming(from, &service, &rule).await;
                return;
            }
            if action == "suggestions" {
                suggestions(from, &service, &rule).await;
                return;
            }
            if action == "lyrics" {
                lyrics(from, &service, &rule).await;
                return;
            }
            if action == "collection" {
                collection(from, &service, &rule).await;
                return;
            }
            if action == "quit" {
                service.stop().await;
                app.exit(0);
                return;
            }
            let result = match action.as_str() {
                "notch" => service
                    .quick_change(QuickChange::Notch { enabled })
                    .await
                    .map(|_| ()),
                "notchNowPlaying" => service
                    .quick_change(QuickChange::NotchNowPlaying { enabled })
                    .await
                    .map(|_| ()),
                "notchFullscreen" => service
                    .quick_change(QuickChange::NotchFullscreen { enabled })
                    .await
                    .map(|_| ()),
                "enabled" => service
                    .quick_change(QuickChange::Enabled { enabled })
                    .await
                    .map(|_| ()),
                "rule" => service
                    .quick_change(QuickChange::Rule { id: rule, enabled })
                    .await
                    .map(|_| ()),
                "transport" => match serde_json::from_str(&rule) {
                    Ok(request) => service.transport(request).await,
                    Err(_) => Err(crate::model::err("Geçersiz medya komutu")),
                },
                "play" | "pause" | "resumeAutomation" => service.media(action).await,
                "playTarget" => play_target(&app, &rule).await,
                "queue" => service.queue(rule).await,
                "queueEdit" => match serde_json::from_str(&rule) {
                    Ok(request) => service.edit_queue(request).await,
                    Err(_) => Err(crate::model::err("Geçersiz medya komutu")),
                },
                "like" => match serde_json::from_str(&rule) {
                    Ok(request) => service.like(request).await,
                    Err(_) => Err(crate::model::err("Geçersiz medya komutu")),
                },
                "savePlaylist" => match serde_json::from_str(&rule) {
                    Ok(request) => service.save_to_playlist(request).await,
                    Err(_) => Err(crate::model::err("Geçersiz medya komutu")),
                },
                "keep" => keep_here(from, &service).await,
                "undoKeep" => service.undo_keep().await,
                "favorite" => item(&rule).and_then(|item| {
                    app.state::<crate::library::Library>()
                        .favorite(item, enabled)
                }),
                "clearRecents" => app.state::<crate::library::Library>().clear_recents(),
                _ => Err(crate::model::err("Bilinmeyen menü komutu")),
            };
            if let Ok(snapshot) = service.get() {
                publish(&snapshot);
            }
            let language = service
                .get()
                .map(|s| s.settings.language)
                .unwrap_or_default();
            let error = result.err().map(|e| {
                CString::new(crate::i18n::text(language, &e.to_string()).replace('\0', ""))
                    .unwrap_or_default()
            });
            unsafe {
                let message = error.as_ref().map_or(std::ptr::null(), |s| s.as_ptr());
                if from == Surface::Notch {
                    deskody_notch_result(message);
                } else {
                    deskody_menu_result(message);
                }
            }
        });
    }
}

#[tauri::command]
async fn media_transport(
    request: crate::model::TransportRequest,
    service: State<'_, Service>,
) -> Result<(), String> {
    service.transport(request).await.map_err(|e| e.to_string())
}
#[tauri::command]
async fn like_track(
    request: crate::model::LikeRequest,
    service: State<'_, Service>,
) -> Result<(), String> {
    service.like(request).await.map_err(|e| e.to_string())
}
#[tauri::command]
async fn list_playlists(
    player_id: String,
    track_id: String,
    service: State<'_, Service>,
) -> Result<Vec<crate::model::Playlist>, String> {
    service
        .playlists(player_id, track_id)
        .await
        .map_err(|e| e.to_string())
}
#[tauri::command]
async fn save_to_playlist(
    request: crate::model::SaveRequest,
    service: State<'_, Service>,
) -> Result<(), String> {
    service
        .save_to_playlist(request)
        .await
        .map_err(|e| e.to_string())
}
#[tauri::command]
fn observe_media(window: tauri::WebviewWindow, service: State<'_, Service>) {
    if window.is_visible().unwrap_or(false) {
        service.observe_media();
    }
}

#[tauri::command]
async fn quick_change(
    change: QuickChange,
    service: State<'_, Service>,
) -> Result<Settings, String> {
    service
        .quick_change(change)
        .await
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn open_main(app: tauri::AppHandle) -> Result<(), String> {
    let handle = app.clone();
    app.run_on_main_thread(move || show(&handle))
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn close_panel(app: tauri::AppHandle) -> Result<(), String> {
    let handle = app.clone();
    app.run_on_main_thread(move || hide_panel(&handle))
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn quit_app(app: tauri::AppHandle) {
    app.state::<Service>().stop().await;
    app.exit(0);
}

#[cfg(target_os = "macos")]
fn hide_panel(_: &tauri::AppHandle) {
    // Called exclusively by setup/window/tray events or run_on_main_thread.
    unsafe {
        mac_menu::deskody_menu_hide();
    }
}

#[cfg(not(target_os = "macos"))]
fn hide_panel(app: &tauri::AppHandle) {
    if let Some(window) = app.get_webview_window("tray-panel") {
        if window.is_visible().unwrap_or(false) {
            if let Ok(mut closed) = app.state::<PanelState>().0.lock() {
                *closed = Some(Instant::now());
            }
            let _ = window.hide();
        }
    }
}

#[cfg(not(target_os = "macos"))]
fn toggle_panel(app: &tauri::AppHandle, rect: Option<tauri::Rect>) -> tauri::Result<()> {
    let Some(window) = app.get_webview_window("tray-panel") else {
        return Ok(());
    };
    if window.is_visible()? {
        hide_panel(app);
        return Ok(());
    }
    // Clicking the tray can send blur before mouse-up; do not reopen on that click.
    if app
        .state::<PanelState>()
        .0
        .lock()
        .ok()
        .and_then(|closed| *closed)
        .is_some_and(|t| t.elapsed() < Duration::from_millis(250))
    {
        return Ok(());
    }
    let fallback = app.primary_monitor()?;
    let monitor = if let Some(rect) = rect {
        let scale = fallback.as_ref().map(|m| m.scale_factor()).unwrap_or(1.0);
        let position = rect.position.to_physical::<f64>(scale);
        app.monitor_from_point(position.x, position.y)?.or(fallback)
    } else {
        fallback
    };
    if let Some(monitor) = monitor {
        let scale = monitor.scale_factor();
        let area = monitor.work_area();
        let margin = 8.0 * scale;
        let width = (380.0 * scale).min((area.size.width as f64 - 2.0 * margin).max(1.0));
        let height = (580.0 * scale).min((area.size.height as f64 - 2.0 * margin).max(1.0));
        let left = area.position.x as f64 + margin;
        let top = area.position.y as f64 + margin;
        let right = (area.position.x as f64 + area.size.width as f64 - width - margin).max(left);
        let bottom = (area.position.y as f64 + area.size.height as f64 - height - margin).max(top);
        let (x, y) = rect
            .map(|rect| {
                let pos = rect.position.to_physical::<f64>(scale);
                let size = rect.size.to_physical::<f64>(scale);
                let below = pos.y + size.height + margin;
                let y = if below + height <= area.position.y as f64 + area.size.height as f64 {
                    below
                } else {
                    pos.y - height - margin
                };
                (
                    (pos.x + size.width / 2.0 - width / 2.0).clamp(left, right),
                    y.clamp(top, bottom),
                )
            })
            .unwrap_or((right, top));
        window.set_size(tauri::PhysicalSize::new(width as u32, height as u32))?;
        window.set_position(tauri::PhysicalPosition::new(x as i32, y as i32))?;
    }
    window.show()?;
    window.set_focus()?;
    // A disabled engine polls slowly, so opening the panel requests fresh player state.
    app.state::<Service>().refresh();
    Ok(())
}

#[derive(serde::Serialize)]
struct SearchCover {
    urls: Vec<String>,
    artwork: String,
}

#[tauri::command]
async fn search_tracks(
    covers: tauri::ipc::Channel<SearchCover>,
    source: crate::search::Source,
    kind: crate::search::Kind,
    query: String,
    service: State<'_, Service>,
) -> Result<Vec<crate::search::Track>, String> {
    search_catalogue(
        &service,
        &LIST_COVERS,
        Some(source),
        kind,
        query,
        move |cover| {
            let _ = covers.send(cover);
        },
    )
    .await
}

/// Shared by the main window, the menu and the notch. Without a source, use the committed player's.
async fn search_catalogue(
    service: &Service,
    list: &'static AtomicU64,
    source: Option<crate::search::Source>,
    kind: crate::search::Kind,
    query: String,
    covers: impl Fn(SearchCover) + Clone + Send + 'static,
) -> Result<Vec<crate::search::Track>, String> {
    static SLOTS: tokio::sync::Semaphore = tokio::sync::Semaphore::const_new(3);
    let permit = SLOTS
        .try_acquire()
        .map_err(|_| "Arama devam ediyor. Biraz sonra tekrar dene.")?;
    let settings = service.get().map_err(|e| e.to_string())?.settings;
    let source = source
        .or_else(|| crate::search::source(&settings))
        .ok_or("Arama için önce müzik kaynağını Ayarlar’da kaydet.")?;
    let generation = next_covers(list);
    let tracks = tauri::async_runtime::spawn_blocking(move || {
        let _permit = permit;
        crate::search::search(&settings, source, kind, &query)
    })
    .await
    .map_err(|_| "Şarkı araması tamamlanamadı.")?
    .map_err(|e| e.to_string())?;

    // Return text immediately.
    let images = tracks.iter().map(|t| (t.url.clone(), t.cover.clone()));
    send_covers(list, generation, images, covers);
    Ok(tracks)
}

/// The list on screen. Covers of an earlier one are no longer downloaded.
static LIST_COVERS: AtomicU64 = AtomicU64::new(0);
fn next_covers(latest: &AtomicU64) -> u64 {
    latest.fetch_add(1, std::sync::atomic::Ordering::Relaxed) + 1
}
/// Downloads the covers of a list in the background, from the top down.
fn send_covers(
    latest: &'static AtomicU64,
    generation: u64,
    images: impl Iterator<Item = (String, Option<String>)>,
    covers: impl Fn(SearchCover) + Clone + Send + 'static,
) {
    static DOWNLOADS: tokio::sync::Semaphore = tokio::sync::Semaphore::const_new(4);
    let latest = || latest.load(std::sync::atomic::Ordering::Relaxed);
    // Albums shared by several results need one download.
    let mut groups: Vec<(String, Vec<String>)> = Vec::new();
    for (url, image) in images {
        let Some(image) = image else { continue };
        match groups.iter_mut().find(|(known, _)| *known == image) {
            Some((_, urls)) => urls.push(url),
            None => groups.push((image, vec![url])),
        }
    }
    for (image, urls) in groups {
        let covers = covers.clone();
        tauri::async_runtime::spawn(async move {
            let Ok(permit) = DOWNLOADS.acquire().await else {
                return;
            };
            if generation != latest() {
                return;
            }
            tauri::async_runtime::spawn_blocking(move || {
                let _permit = permit;
                if let Some(artwork) = crate::artwork::search_cover(&image) {
                    if generation == latest() {
                        covers(SearchCover { urls, artwork });
                    }
                }
            })
            .await
            .ok();
        });
    }
}

#[tauri::command]
async fn list_applications() -> Result<Vec<crate::model::InstalledApplication>, String> {
    tauri::async_runtime::spawn_blocking(crate::applications::list)
        .await
        .map_err(|e| e.to_string())?
        .map_err(|e| e.to_string())
}
/// Data URIs by application; what has no icon is left out.
#[tauri::command]
async fn application_icons(
    ids: Vec<String>,
) -> Result<std::collections::HashMap<String, String>, String> {
    tauri::async_runtime::spawn_blocking(move || crate::applications::icons(ids))
        .await
        .map_err(|e| e.to_string())
}
/// The covers known for the music of the saved rules, by the address in the rule.
#[tauri::command]
async fn rule_covers(
    service: State<'_, Service>,
    covers: State<'_, crate::covers::Covers>,
) -> Result<std::collections::HashMap<String, String>, String> {
    let rules = service.get().map_err(|e| e.to_string())?.settings.rules;
    let covers = covers.inner().clone();
    tauri::async_runtime::spawn_blocking(move || {
        rules
            .into_iter()
            .filter_map(|rule| match rule.action {
                crate::model::Action::Play { playlist, .. } => playlist,
                _ => None,
            })
            .filter_map(|music| covers.get(&music).map(|cover| (music, cover)))
            .collect()
    })
    .await
    .map_err(|e| e.to_string())
}
/// Keeps the cover a search showed for the music of a rule.
#[tauri::command]
async fn keep_cover(
    music: String,
    artwork: String,
    covers: State<'_, crate::covers::Covers>,
) -> Result<(), String> {
    let covers = covers.inner().clone();
    tauri::async_runtime::spawn_blocking(move || covers.put(&music, &artwork))
        .await
        .map_err(|e| e.to_string())?
        .map_err(|e| e.to_string())
}
/// Opens the chosen music source, because the person asked for it.
#[tauri::command]
async fn open_source(service: State<'_, Service>) -> Result<(), String> {
    let settings = service.get().map_err(|e| e.to_string())?.settings;
    let address = match crate::search::source(&settings) {
        Some(crate::search::Source::YoutubeMusic) => "https://music.youtube.com/",
        Some(crate::search::Source::Spotify) => "spotify:",
        None => return Err("Önce Ayarlar’dan bir müzik kaynağı seç.".into()),
    };
    tauri::async_runtime::spawn_blocking(move || crate::spotify::open_browser(address))
        .await
        .map_err(|e| e.to_string())?
        .map_err(|e| e.to_string())
}
#[tauri::command]
fn get_snapshot(service: State<'_, Service>) -> Result<Snapshot, String> {
    service.get().map_err(|e| e.to_string())
}
#[tauri::command]
async fn save_settings(
    settings: Settings,
    service: State<'_, Service>,
    covers: State<'_, crate::covers::Covers>,
) -> Result<Settings, String> {
    let saved = service.save(settings).await.map_err(|e| e.to_string())?;
    covers.prune(&saved.rules);
    Ok(saved)
}
#[tauri::command]
async fn request_permission(
    kind: String,
    service: State<'_, Service>,
) -> Result<crate::model::Permissions, String> {
    service.permission(kind).await.map_err(|e| e.to_string())
}
#[tauri::command]
async fn media_action(action: String, service: State<'_, Service>) -> Result<(), String> {
    service.media(action).await.map_err(|e| e.to_string())
}
#[tauri::command]
fn refresh_status(service: State<'_, Service>) {
    service.refresh();
}
#[tauri::command]
fn get_pairing_token(service: State<'_, Service>) -> Result<String, String> {
    service
        .bridge
        .lock()
        .map(|b| b.token())
        .map_err(|_| "Kilit hatası".into())
}

#[tauri::command]
fn renew_pairing_token(service: State<'_, Service>) -> Result<String, String> {
    service
        .bridge
        .lock()
        .map_err(|_| "Kilit hatası".to_string())?
        .renew()
        .map_err(|e| e.to_string())
}

/// None where packages cannot update themselves.
#[tauri::command]
fn update_status(_app: tauri::AppHandle) -> Option<crate::updates::UpdateStatus> {
    #[cfg(target_os = "macos")]
    return Some(_app.state::<crate::updates::Updates>().get());
    #[cfg(not(target_os = "macos"))]
    None
}

#[tauri::command]
async fn check_update(
    _app: tauri::AppHandle,
) -> Result<Option<crate::updates::UpdateStatus>, String> {
    #[cfg(target_os = "macos")]
    return crate::updates::plugin::check(&_app).await.map(Some);
    #[cfg(not(target_os = "macos"))]
    Ok(None)
}

#[tauri::command]
async fn install_update(_app: tauri::AppHandle) {
    #[cfg(target_os = "macos")]
    crate::updates::plugin::install(&_app).await;
}

#[tauri::command]
async fn login_start() -> Result<Option<crate::login::LoginStart>, String> {
    tauri::async_runtime::spawn_blocking(crate::login::get)
        .await
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn set_login_start(enabled: bool) -> Result<Option<crate::login::LoginStart>, String> {
    tauri::async_runtime::spawn_blocking(move || crate::login::set(enabled))
        .await
        .map_err(|e| e.to_string())?
        .map_err(|e| e.to_string())
}

#[cfg(target_os = "macos")]
pub(crate) fn publish_menu(app: &tauri::AppHandle) {
    if let Ok(snapshot) = app.state::<Service>().get() {
        mac_menu::publish(&snapshot);
    }
}

#[tauri::command]
async fn open_extension_page(service: State<'_, Service>) -> Result<(), String> {
    let language = service.get().map_err(|e| e.to_string())?.settings.language;
    tauri::async_runtime::spawn_blocking(move || {
        crate::spotify::open_browser(crate::browser::store_url(language))
    })
    .await
    .map_err(|e| e.to_string())?
    .map_err(|e| e.to_string())
}

#[tauri::command]
async fn spotify_connect(disconnect: bool, service: State<'_, Service>) -> Result<(), String> {
    let id = service
        .get()
        .map_err(|e| e.to_string())?
        .settings
        .spotify_client_id;
    tauri::async_runtime::spawn_blocking(move || {
        if disconnect {
            crate::spotify::logout(&id)
        } else {
            crate::spotify::login(&id)
        }
    })
    .await
    .map_err(|e| e.to_string())?
    .map_err(|e| e.to_string())?;
    service.refresh();
    Ok(())
}

fn show(app: &tauri::AppHandle) {
    hide_panel(app);
    #[cfg(target_os = "macos")]
    unsafe {
        mac_menu::deskody_notch_hide();
    }
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
    if let Some(service) = app.try_state::<Service>() {
        service.refresh();
    }
}

pub fn run() {
    #[cfg(target_os = "macos")]
    let updated = crate::updates::plugin::restarted();
    #[cfg(not(target_os = "macos"))]
    let updated = false;
    let builder = tauri::Builder::default();
    #[cfg(target_os = "macos")]
    let builder = builder.plugin(tauri_plugin_updater::Builder::new().build());
    let app = builder
        .plugin(tauri_plugin_single_instance::init(|app, _, _| {
            let handle = app.clone();
            let _ = app.run_on_main_thread(move || show(&handle));
        }))
        .invoke_handler(tauri::generate_handler![
            media_transport,
            like_track,
            list_playlists,
            save_to_playlist,
            observe_media,
            quick_change,
            open_main,
            close_panel,
            quit_app,
            get_snapshot,
            list_applications,
            application_icons,
            rule_covers,
            keep_cover,
            open_source,
            search_tracks,
            save_settings,
            request_permission,
            media_action,
            refresh_status,
            get_pairing_token,
            renew_pairing_token,
            open_extension_page,
            update_status,
            check_update,
            install_update,
            login_start,
            set_login_start,
            spotify_connect
        ])
        .setup(move |app| {
            #[cfg(not(target_os = "macos"))]
            {
                app.manage(PanelState::default());
                let config = app
                    .config()
                    .app
                    .windows
                    .iter()
                    .find(|window| window.label == "tray-panel")
                    .ok_or("Hızlı panel yapılandırması bulunamadı")?;
                tauri::WebviewWindowBuilder::from_config(app, config)?.build()?;
            }
            #[cfg(target_os = "macos")]
            mac_menu::initialize(app.handle());
            let handle = app.handle().clone();
            let directory = std::env::var_os("DESKODY_CONFIG_DIR")
                .or_else(|| std::env::var_os("MUSIC_OPTIMIZER_CONFIG_DIR"))
                .map(std::path::PathBuf::from)
                .unwrap_or(app.path().app_config_dir()?);
            let first_run = !directory.join("settings.json").exists();
            #[cfg(target_os = "macos")]
            {
                app.manage(crate::library::Library::load(&directory));
                app.manage(crate::updates::Updates::default());
            }
            let covers = crate::covers::Covers::load(&directory);
            app.manage(covers.clone());
            let service = Service::start(directory, move |snapshot| {
                covers.observe(&snapshot.settings, &snapshot.status);
                #[cfg(target_os = "macos")]
                mac_menu::publish(&snapshot);
                if let Some(menu) = handle.try_state::<LocalizedMenu>() {
                    menu.update(snapshot.settings.language);
                }
                let _ = handle.emit("deskody://status", snapshot);
            })?;
            let bridge = service.bridge.clone();
            app.state::<crate::covers::Covers>()
                .prune(&service.get()?.settings.rules);
            app.manage(service);
            tauri::async_runtime::spawn(crate::browser::serve(bridge));
            let panel = MenuItem::with_id(
                app,
                "panel",
                crate::i18n::text(
                    app.state::<Service>().get()?.settings.language,
                    "Hızlı kontrol",
                ),
                true,
                None::<&str>,
            )?;
            let open = MenuItem::with_id(
                app,
                "open",
                crate::i18n::text(
                    app.state::<Service>().get()?.settings.language,
                    "Deskody’yi aç",
                ),
                true,
                None::<&str>,
            )?;
            let toggle = MenuItem::with_id(
                app,
                "toggle",
                crate::i18n::text(
                    app.state::<Service>().get()?.settings.language,
                    "Otomasyonu aç / kapat",
                ),
                true,
                None::<&str>,
            )?;
            let quit = MenuItem::with_id(
                app,
                "quit",
                crate::i18n::text(app.state::<Service>().get()?.settings.language, "Çıkış"),
                true,
                None::<&str>,
            )?;
            let menu = Menu::with_items(app, &[&panel, &toggle, &open, &quit])?;
            app.manage(LocalizedMenu {
                language: std::sync::Mutex::new(app.state::<Service>().get()?.settings.language),
                items: vec![
                    ("Hızlı kontrol", panel),
                    ("Deskody’yi aç", open),
                    ("Otomasyonu aç / kapat", toggle),
                    ("Çıkış", quit),
                ],
            });
            let icon = tauri::image::Image::from_bytes(include_bytes!("../icons/tray.png"))?;
            let tray = TrayIconBuilder::with_id("main-tray")
                .icon(icon)
                .icon_as_template(true)
                .tooltip("Deskody")
                .menu(&menu)
                .show_menu_on_left_click(cfg!(target_os = "macos"))
                .on_menu_event(|app, event| match event.id.as_ref() {
                    #[cfg(not(target_os = "macos"))]
                    "panel" => {
                        let rect = app
                            .tray_by_id("main-tray")
                            .and_then(|tray| tray.rect().ok().flatten());
                        if let Err(error) = toggle_panel(app, rect) {
                            eprintln!("Hızlı panel: {error}");
                        }
                    }
                    "open" => show(app),
                    "toggle" => {
                        let handle = app.clone();
                        tauri::async_runtime::spawn(async move {
                            let service = handle.state::<Service>();
                            let _ = service.quick_change(QuickChange::ToggleEnabled).await;
                        });
                    }
                    "quit" => {
                        let handle = app.clone();
                        tauri::async_runtime::spawn(async move {
                            handle.state::<Service>().stop().await;
                            handle.exit(0);
                        });
                    }
                    _ => (),
                })
                .on_tray_icon_event(|_tray, _event| {
                    #[cfg(not(target_os = "macos"))]
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        rect,
                        ..
                    } = _event
                    {
                        if let Err(error) = toggle_panel(_tray.app_handle(), Some(rect)) {
                            eprintln!("Hızlı panel: {error}");
                        }
                    }
                })
                .build(app)?;
            #[cfg(target_os = "macos")]
            {
                mac_menu::publish(&app.state::<Service>().get()?);
                let attached = tray.with_inner_tray_icon(|tray| {
                    tray.ns_status_item().is_some_and(|item| unsafe {
                        mac_menu::deskody_menu_create(
                            &*item as *const _ as *mut std::ffi::c_void,
                            mac_menu::action,
                        )
                    })
                })?;
                if !attached {
                    return Err("macOS menüsü oluşturulamadı".into());
                }
                if !unsafe { mac_menu::deskody_notch_create(mac_menu::notch_action) } {
                    return Err("Deskody Notch oluşturulamadı".into());
                }
                unsafe { mac_menu::mo_observe_activation(mac_menu::application_activated) };
            }
            #[cfg(not(target_os = "macos"))]
            let _ = tray;
            #[cfg(target_os = "macos")]
            app.set_activation_policy(tauri::ActivationPolicy::Accessory);
            #[cfg(target_os = "macos")]
            crate::updates::plugin::watch(app.handle());
            if updated || first_run || !app.state::<Service>().get()?.settings.onboarding_done {
                show(app.handle());
            }
            Ok(())
        })
        .on_window_event(|window, event| {
            #[cfg(not(target_os = "macos"))]
            if window.label() == "tray-panel" && matches!(event, tauri::WindowEvent::Focused(false))
            {
                hide_panel(window.app_handle());
            }
            if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                api.prevent_close();
                let _ = window.hide();
            }
        })
        .build(tauri::generate_context!())
        .expect("Deskody başlatılamadı");
    app.run(|handle, event| match event {
        #[cfg(target_os = "macos")]
        tauri::RunEvent::Reopen { .. } => show(handle),
        tauri::RunEvent::ExitRequested {
            code: None, api, ..
        } => {
            api.prevent_exit();
            let handle = handle.clone();
            tauri::async_runtime::spawn(async move {
                handle.state::<Service>().stop().await;
                handle.exit(0);
            });
        }
        tauri::RunEvent::Exit => {
            #[cfg(target_os = "macos")]
            unsafe {
                mac_menu::deskody_notch_destroy();
                mac_menu::deskody_menu_destroy();
            }
            handle.state::<Service>().shutdown();
        }
        _ => (),
    });
}
