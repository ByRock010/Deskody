//! The control tool bundled with Spotify for macOS. No URL activation or OAuth.
use crate::{config::spotify_uri, model::*, process};
use serde::Deserialize;
use std::{
    ffi::{c_char, CStr},
    time::Duration,
};

unsafe extern "C" {
    fn mo_spotify_cli_path(output: *mut *mut c_char) -> i32;
    fn mo_free(pointer: *mut c_char);
}

fn cli_path() -> Result<String> {
    let mut pointer = std::ptr::null_mut();
    let code = unsafe { mo_spotify_cli_path(&mut pointer) };
    match code {
        0 if !pointer.is_null() => (),
        -600 => return Err(err("Spotify masaüstü uygulamasını açıp hesabına giriş yapın")),
        -43 => return Err(err("Spotify’ın bu sürümünde arka plan kontrol aracı yok. Spotify masaüstü uygulamasını güncelleyip yeniden açın.")),
        // errSecCSReqFailed
        -67050 => return Err(err("Çalışan Spotify’ın imzası doğrulanamadı. Spotify’ı spotify.com adresinden yeniden kurun.")),
        _ => return Err(err(format!("Spotify arka plan kontrol aracı bulunamadı ({code})"))),
    }
    unsafe {
        let path = CStr::from_ptr(pointer).to_str().map(str::to_owned);
        mo_free(pointer);
        path.map_err(|_| err("Spotify uygulama yolu okunamadı"))
    }
}

pub fn search(query: &str, kind: &str) -> Result<String> {
    // Never interpret a search term as a CLI flag.
    if query.starts_with('-') {
        return Err(err("Spotify araması kısa çizgiyle başlayamaz."));
    }
    process::run(
        &cli_path()?,
        &[
            "search", query, "--type", kind, "--limit", "12", "--format", "json",
        ],
        Duration::from_secs(6),
    )
    .map_err(|_| {
        err("Spotify’da arama yapılamadı. Spotify’ı güncelleyip giriş yaptığından emin ol.")
    })
}

pub fn play(uri: &str) -> Result<()> {
    // Validate before running any command, even when called outside the engine.
    let uri = spotify_uri(uri)?;
    let path = cli_path()?;
    play_with(&uri, |args| {
        process::run(&path, args, Duration::from_secs(4))
            .map_err(|e| err(format!("Spotify arka plan komutu başarısız: {e}")))
    })
}

#[derive(Deserialize)]
struct Devices {
    active_device_id: Option<String>,
    devices: Vec<Device>,
}
#[derive(Deserialize)]
struct Device {
    device_id: String,
    is_self: bool,
}

/// Check that playback would stay on this Mac. Returns the device to name
/// explicitly when nothing is active but Connect also lists other devices.
fn local_target(json: &str) -> Result<Option<String>> {
    let devices: Devices = serde_json::from_str(json)
        .map_err(|_| err("Spotify cihaz bilgisi okunamadı. Spotify’ı güncelleyip yeniden açın."))?;
    let mut local = devices.devices.iter().filter(|d| d.is_self);
    let device = local.next().ok_or_else(|| err("Bu Mac’in Spotify oturumu bulunamadı. Spotify’da hesabına giriş yapıp bir kez Çal’a bas."))?;
    if local.next().is_some()
        || !device
            .device_id
            .starts_with(|c: char| c.is_ascii_alphanumeric())
        || device.device_id.len() > 256
        || !device
            .device_id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || c == b'-' || c == b'_')
    {
        return Err(err("Spotify yerel cihaz kimliği doğrulanamadı"));
    }
    // An idle Spotify reports a missing, null or empty active device.
    match devices
        .active_device_id
        .as_deref()
        .filter(|id| !id.is_empty())
    {
        Some(active) if active == device.device_id => Ok(None),
        Some(_) => Err(err(
            "Spotify başka bir cihazda çalıyor. Devam etmek için Spotify’da bu Mac’i seçin.",
        )),
        None if devices.devices.len() == 1 => Ok(None),
        None => Ok(Some(device.device_id.clone())),
    }
}

fn play_with(uri: &str, mut run: impl FnMut(&[&str]) -> Result<String>) -> Result<()> {
    let uri = spotify_uri(uri)?;
    // The CLI's --device flag may transfer playback, so use it only when no device is
    // active. Otherwise the listener selects the Mac in Spotify.
    let target = local_target(&run(&["devices", "list", "--format", "json"])?)?;
    let mut command = vec!["play", &uri, "--format", "json"];
    if let Some(id) = &target {
        command.extend(["--device", id]);
    }
    // A successful play returns empty stdout (even with --format json).
    // Never fall back to PCtx/open: those activate Spotify on affected versions.
    let response = run(&command)?;
    if !response.trim().is_empty() {
        return Err(err(
            "Spotify beklenmeyen bir oynatma yanıtı verdi. Spotify’ı güncelleyip yeniden açın.",
        ));
    }
    Ok(())
}

fn track_uri(uri: &str) -> Result<String> {
    spotify_uri(uri)
        .ok()
        .filter(|uri| uri.starts_with("spotify:track:"))
        .ok_or_else(|| err("Spotify’da bu işlem yalnızca şarkılarla yapılabilir."))
}

fn run_tool(args: &[&str]) -> Result<String> {
    process::run(&cli_path()?, args, Duration::from_secs(3))
        .map_err(|e| err(format!("Spotify arka plan komutu başarısız: {e}")))
}

pub fn queue(uri: &str) -> Result<()> {
    queue_with(uri, run_tool)
}
pub fn liked(uri: &str) -> Result<bool> {
    liked_with(uri, &mut run_tool)
}
pub fn set_liked(uri: &str, liked: bool) -> Result<()> {
    set_liked_with(uri, liked, run_tool)
}

pub fn playlists(track: &str) -> Result<Vec<Playlist>> {
    playlists_with(track, read_library)
}
pub fn save(track: &str, playlist: &str) -> Result<()> {
    save_with(track, playlist, read_library)
}
pub fn collection() -> Result<Vec<SavedMusic>> {
    collection_with(read_library)
}
pub fn edit_queue(entry: &str, edit: &QueueEdit) -> Result<()> {
    edit_queue_with(entry, edit, run_tool)
}
pub fn upcoming() -> Result<Vec<SavedMusic>> {
    upcoming_with(run_tool)
}
/// The mixes change once a day. Until then `more` goes on to their next songs.
pub fn suggestions(more: bool) -> Result<Vec<SavedMusic>> {
    use std::sync::atomic::{AtomicUsize, Ordering};
    static ROUND: AtomicUsize = AtomicUsize::new(0);
    let round = ROUND.load(Ordering::Relaxed) + usize::from(more);
    let songs = suggestions_with(round, read_library)?;
    ROUND.store(round, Ordering::Relaxed);
    Ok(songs)
}
/// Whole playlists do not fit the output limit of the other commands.
fn read_library(args: &[&str]) -> Result<String> {
    process::run_up_to(8 << 20, &cli_path()?, args, Duration::from_secs(6))
        .map_err(|e| err(format!("Spotify arka plan komutu başarısız: {e}")))
}

/// The tool reports success even for changes Spotify ignores, so read them back.
fn confirmed(mut changed: impl FnMut() -> Result<bool>) -> Result<()> {
    for attempt in 0..4 {
        if attempt > 0 {
            std::thread::sleep(Duration::from_millis(150));
        }
        if changed()? {
            return Ok(());
        }
    }
    Err(err("Spotify değişikliği onaylamadı. Tekrar dene."))
}

fn queued(json: &str) -> Result<Vec<(String, String)>> {
    Ok(playing_and_queued(json)?.1)
}
type Place = (String, String);
/// The link and the place of the current song and of those that follow.
fn playing_and_queued(json: &str) -> Result<(Place, Vec<Place>)> {
    #[derive(Deserialize)]
    struct Queue {
        #[serde(default)]
        currently_playing: Option<Entry>,
        next_tracks: Vec<Entry>,
    }
    #[derive(Default, Deserialize)]
    struct Entry {
        uri: String,
        #[serde(default)]
        uid: String,
    }
    let queue: Queue =
        serde_json::from_str(json).map_err(|_| err("Spotify çalma sırası okunamadı."))?;
    let place = |entry: Entry| (entry.uri, entry.uid);
    Ok((
        place(queue.currently_playing.unwrap_or_default()),
        queue.next_tracks.into_iter().map(place).collect(),
    ))
}

/// The songs after the current one, in Spotify's order.
fn upcoming_with(run: impl Fn(&[&str]) -> Result<String>) -> Result<Vec<SavedMusic>> {
    #[derive(Deserialize)]
    struct Queue {
        next_tracks: Vec<Song>,
    }
    #[derive(Deserialize)]
    struct Song {
        uri: String,
        #[serde(default)]
        name: String,
        #[serde(default)]
        artist: String,
        #[serde(default)]
        uid: String,
    }
    let queue: Queue = serde_json::from_str(&run(&["queue", "list", "--format", "json"])?)
        .map_err(|_| err("Spotify çalma sırası okunamadı."))?;
    let songs = queue.next_tracks.into_iter().filter_map(|song| {
        SavedMusic {
            kind: crate::search::Kind::Track,
            title: song.name,
            artist: song.artist,
            detail: String::new(),
            url: track_uri(&song.uri).ok()?,
            cover: None,
            entry: song.uid,
        }
        .checked_song()
    });
    let mut songs: Vec<_> = songs.take(50).collect();
    // Places with the same name cannot be told apart, so they cannot be changed either.
    for index in 0..songs.len() {
        let entry = songs[index].entry.clone();
        if songs.iter().filter(|song| song.entry == entry).count() > 1 {
            songs
                .iter_mut()
                .filter(|song| song.entry == entry)
                .for_each(|song| song.entry.clear());
        }
    }
    add_covers(&mut songs, run);
    Ok(songs)
}
/// The names are enough to choose from; covers are extra.
fn add_covers(songs: &mut [SavedMusic], run: impl Fn(&[&str]) -> Result<String>) {
    #[derive(Default, Deserialize)]
    struct Details {
        entities: Vec<Entity>,
    }
    #[derive(Deserialize)]
    struct Entity {
        uri: String,
        #[serde(default)]
        image_url: Option<String>,
    }
    if songs.is_empty() {
        return;
    }
    let mut command = vec!["lookup"];
    command.extend(songs.iter().map(|song| song.url.as_str()));
    command.extend(["--format", "json"]);
    let details: Details = run(&command)
        .ok()
        .and_then(|json| serde_json::from_str(&json).ok())
        .unwrap_or_default();
    let covers: std::collections::HashMap<_, _> = details
        .entities
        .into_iter()
        .filter_map(|e| Some((e.uri, e.image_url?)))
        .filter(|(_, cover)| crate::artwork::allowed_url(cover))
        .collect();
    for song in songs {
        song.cover = covers.get(&song.url).cloned();
    }
}

/// Songs from the user's own Daily Mixes, each in turn. The tool has no command for Spotify's
/// home page, but its search finds the mixes made for the signed-in user. Another `round`
/// begins further down in each mix.
fn suggestions_with(
    round: usize,
    run: impl Fn(&[&str]) -> Result<String> + Sync,
) -> Result<Vec<SavedMusic>> {
    #[derive(Deserialize)]
    struct Found {
        playlists: Vec<Item>,
    }
    let unreadable = || err("Spotify önerileri okunamadı.");
    let found: Found = serde_json::from_str(&run(&[
        "search",
        "Daily Mix",
        "--type",
        "playlist",
        "--limit",
        "20",
        "--format",
        "json",
    ])?)
    .map_err(|_| unreadable())?;
    // Anyone can name a playlist like this; only Spotify's own have such an ID.
    let mut mixes: Vec<_> = found
        .playlists
        .into_iter()
        .filter(|item| {
            item.name.starts_with("Daily Mix ")
                && item.uri.starts_with("spotify:playlist:37i9dQZF1E")
        })
        .collect();
    mixes.sort_by(|a, b| a.name.cmp(&b.name));
    mixes.truncate(6);
    let uris: Vec<_> = mixes.iter().map(|mix| mix.uri.as_str()).collect();
    let contents = Content::read_all(&uris, &run);
    if !contents.is_empty() && contents.iter().all(Result::is_err) {
        return Err(unreadable());
    }
    let mixes: Vec<_> = contents
        .into_iter()
        .flatten()
        .map(|mix| mix.tracks)
        .collect();
    let longest = mixes.iter().map(Vec::len).max().unwrap_or(0);
    let mut songs: Vec<SavedMusic> = Vec::new();
    for turn in 0..longest {
        for mix in mixes.iter().filter(|mix| turn < mix.len()) {
            let track = &mix[(round % mix.len() * 4 + turn) % mix.len()];
            let Ok(url) = track_uri(&track.uri) else {
                continue;
            };
            let song = SavedMusic {
                kind: crate::search::Kind::Track,
                title: track.name.clone(),
                artist: track.artists.join(", "),
                detail: String::new(),
                url,
                cover: None,
                entry: String::new(),
            };
            songs.extend(
                song.checked_song()
                    .filter(|song| songs.iter().all(|other| other.url != song.url)),
            );
        }
        if songs.len() >= 20 {
            break;
        }
    }
    songs.truncate(20);
    add_covers(&mut songs, run);
    Ok(songs)
}

fn queue_with(uri: &str, mut run: impl FnMut(&[&str]) -> Result<String>) -> Result<()> {
    let uri = track_uri(uri)?;
    if local_target(&run(&["devices", "list", "--format", "json"])?)?.is_some() {
        return Err(err("Sıraya eklemek için önce bu Mac’te bir şarkı çal."));
    }
    const LIST: [&str; 4] = ["queue", "list", "--format", "json"];
    let before = queued(&run(&LIST)?)?;
    run(&["queue", "add", &uri])?;
    confirmed(|| Ok(queued(&run(&LIST)?)? != before))
}

/// Spotify numbers the songs it returns after the current one, and has no command to skip to one.
fn edit_queue_with(
    entry: &str,
    edit: &QueueEdit,
    mut run: impl FnMut(&[&str]) -> Result<String>,
) -> Result<()> {
    if local_target(&run(&["devices", "list", "--format", "json"])?)?.is_some() {
        return Err(err("Sırayı değiştirmek için önce bu Mac’te bir şarkı çal."));
    }
    const LIST: [&str; 4] = ["queue", "list", "--format", "json"];
    let (current, songs) = playing_and_queued(&run(&LIST)?)?;
    let changed = || err("Sıra değişti; tekrar deneyin");
    let position = |entry: &str| {
        let mut found = songs
            .iter()
            .enumerate()
            .filter(|(_, (_, uid))| uid == entry);
        // A name that several places share says nothing.
        let first = found.next().map(|(index, _)| index);
        first.filter(|_| found.next().is_none())
    };
    let from = position(entry).ok_or_else(changed)?;
    let mut expected: Vec<_> = songs.iter().map(|(uri, _)| uri.clone()).collect();
    let song = expected.remove(from);
    let to = match edit {
        QueueEdit::Remove => None,
        QueueEdit::Play => Some(0),
        QueueEdit::Move { after: None } => Some(0),
        // It may have started meanwhile.
        QueueEdit::Move { after: Some(after) } if current.1 == *after => Some(0),
        QueueEdit::Move { after: Some(after) } => {
            let after = position(after).ok_or_else(changed)?;
            Some(if from < after { after } else { after + 1 })
        }
    };
    if let Some(to) = to {
        expected.insert(to, song.clone());
    }
    if to != Some(from) {
        let from = from.to_string();
        match to {
            Some(to) => run(&["queue", "move", &from, &to.to_string()])?,
            None => run(&["queue", "remove", &from])?,
        };
        // Spotify may add songs at the end meanwhile, and rename places it moves.
        confirmed(|| {
            let now = queued(&run(&LIST)?)?;
            Ok((to.is_some() || now.iter().all(|(_, uid)| uid != entry))
                && now.len() >= expected.len()
                && now.iter().zip(&expected).all(|((uri, _), e)| uri == e))
        })?;
    }
    if *edit == QueueEdit::Play {
        run(&["next"])?;
        confirmed(|| Ok(playing_and_queued(&run(&LIST)?)?.0 .0 == song))?;
    }
    Ok(())
}

fn liked_with(uri: &str, run: &mut impl FnMut(&[&str]) -> Result<String>) -> Result<bool> {
    let uri = track_uri(uri)?;
    let response = run(&["library", "contains", &uri, "--format", "json"])?;
    serde_json::from_str::<serde_json::Value>(&response)
        .ok()
        .and_then(|value| value["contains"][&uri].as_bool())
        .ok_or_else(|| err("Spotify kitaplığı okunamadı."))
}

fn set_liked_with(
    uri: &str,
    liked: bool,
    mut run: impl FnMut(&[&str]) -> Result<String>,
) -> Result<()> {
    let uri = track_uri(uri)?;
    run(&["library", if liked { "add" } else { "remove" }, &uri])?;
    confirmed(|| Ok(liked_with(&uri, &mut run)? == liked))
}

#[derive(Deserialize)]
struct Content {
    #[serde(default)]
    name: String,
    #[serde(default)]
    is_owned: bool,
    #[serde(default)]
    collaborative: bool,
    #[serde(default)]
    tracks: Vec<Item>,
}
#[derive(Deserialize)]
struct Item {
    uri: String,
    #[serde(default)]
    name: String,
    #[serde(default)]
    artists: Vec<String>,
}
impl Content {
    fn read(uri: &str, run: impl Fn(&[&str]) -> Result<String>) -> Result<Self> {
        serde_json::from_str(&run(&["playlist", "get", uri, "--format", "json"])?)
            .map_err(|_| err("Spotify listeleri okunamadı."))
    }
    /// Each playlist is a separate command. The tool leaves some without an answer when three or
    /// more run at once; two are safe.
    fn read_all(
        uris: &[&str],
        run: impl Fn(&[&str]) -> Result<String> + Sync,
    ) -> Vec<Result<Self>> {
        let next = std::sync::atomic::AtomicUsize::new(0);
        let read = || {
            let mut found = Vec::new();
            loop {
                let index = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                let Some(uri) = uris.get(index) else {
                    return found;
                };
                found.push((index, Self::read(uri, &run)));
            }
        };
        let mut found = std::thread::scope(|scope| {
            let other = scope.spawn(read);
            let mut found = read();
            found.extend(other.join().unwrap_or_default());
            found
        });
        found.sort_by_key(|(index, _)| *index);
        found.into_iter().map(|(_, content)| content).collect()
    }
    fn holds(&self, track: &str) -> bool {
        self.tracks.iter().any(|item| item.uri == track)
    }
}

fn playlists_with(
    track: &str,
    run: impl Fn(&[&str]) -> Result<String> + Sync,
) -> Result<Vec<Playlist>> {
    #[derive(Deserialize)]
    struct Library {
        items: Vec<Item>,
    }
    let track = track_uri(track)?;
    let library: Library = serde_json::from_str(&run(&[
        "library", "list", "--type", "playlist", "--limit", "200", "--format", "json",
    ])?)
    .map_err(|_| err("Spotify listeleri okunamadı."))?;
    // A playlist that is no longer available has no name.
    let candidates: Vec<_> = library
        .items
        .into_iter()
        .filter(|item| !item.name.is_empty() && item.uri.starts_with("spotify:playlist:"))
        .collect();
    // Only the playlist itself says whose it is.
    let uris: Vec<_> = candidates.iter().map(|item| item.uri.as_str()).collect();
    let found = Content::read_all(&uris, run);
    if !found.is_empty() && found.iter().all(Result::is_err) {
        return Err(err("Spotify listeleri okunamadı."));
    }
    Ok(found
        .into_iter()
        .enumerate()
        .filter_map(|(index, content)| {
            let content = content.ok()?;
            (content.is_owned || content.collaborative).then(|| Playlist {
                id: candidates[index].uri.clone(),
                saved: content.holds(&track),
                title: content.name,
            })
        })
        .collect())
}

/// The library in the order Spotify's tool lists it, with covers and owners from `lookup`.
fn collection_with(run: impl Fn(&[&str]) -> Result<String>) -> Result<Vec<SavedMusic>> {
    #[derive(Deserialize)]
    struct Library {
        items: Vec<Saved>,
    }
    #[derive(Deserialize)]
    struct Saved {
        uri: String,
        #[serde(default)]
        name: String,
        #[serde(default)]
        artists: Vec<String>,
    }
    #[derive(Default, Deserialize)]
    struct Details {
        entities: Vec<Entity>,
    }
    #[derive(Deserialize)]
    struct Entity {
        uri: String,
        #[serde(default)]
        contributors: Vec<Contributor>,
        #[serde(default)]
        image_url: Option<String>,
    }
    #[derive(Deserialize)]
    struct Contributor {
        name: String,
    }
    let library: Library = serde_json::from_str(&run(&[
        "library", "list", "--limit", "200", "--format", "json",
    ])?)
    .map_err(|_| err("Spotify kitaplığı okunamadı."))?;
    // A playlist that is no longer available has no name. Podcasts and artists are left out.
    let items: Vec<_> = library
        .items
        .into_iter()
        .filter_map(|item| {
            let uri = spotify_uri(&item.uri).ok()?;
            let kind = match uri.split(':').nth(1)? {
                "playlist" => crate::search::Kind::Playlist,
                "album" => crate::search::Kind::Album,
                _ => return None,
            };
            (!item.name.is_empty()).then_some((kind, uri, item))
        })
        .collect();
    let mut details = std::collections::HashMap::new();
    for part in items.chunks(50) {
        let mut command = vec!["lookup"];
        command.extend(part.iter().map(|(_, uri, _)| uri.as_str()));
        command.extend(["--format", "json"]);
        // The names are enough to choose from; covers and owners are extra.
        let found: Details = run(&command)
            .ok()
            .and_then(|json| serde_json::from_str(&json).ok())
            .unwrap_or_default();
        details.extend(found.entities.into_iter().map(|e| (e.uri.clone(), e)));
    }
    Ok(items
        .into_iter()
        .filter_map(|(kind, uri, item)| {
            let entity = details.remove(&uri);
            let (owners, cover) = entity.map_or((Vec::new(), None), |e| {
                let names = e.contributors.into_iter().map(|c| c.name).collect();
                (names, e.image_url)
            });
            let artists = if item.artists.is_empty() {
                owners
            } else {
                item.artists
            };
            SavedMusic {
                kind,
                title: item.name,
                artist: artists.join(", "),
                detail: String::new(),
                url: uri,
                cover,
                entry: String::new(),
            }
            .checked()
        })
        .collect())
}

fn save_with(track: &str, playlist: &str, run: impl Fn(&[&str]) -> Result<String>) -> Result<()> {
    let track = track_uri(track)?;
    let playlist = spotify_uri(playlist)
        .ok()
        .filter(|uri| uri.starts_with("spotify:playlist:"))
        .ok_or_else(|| err("Geçersiz müzik hedefi"))?;
    if Content::read(&playlist, &run)?.holds(&track) {
        return Err(err("Bu şarkı zaten bu listede."));
    }
    run(&["playlist", "add", &playlist, &track])?;
    confirmed(|| Ok(Content::read(&playlist, &run)?.holds(&track)))
}

#[cfg(test)]
mod tests {
    use super::*;
    const URI: &str = "spotify:track:4LhgwcTWwJQc6DFTkLXVEc";
    fn devices(active: &str) -> String {
        serde_json::json!({"active_device_id":active,"devices":[
            {"device_id":"remote","is_self":false},
            {"device_id":"local","is_self":true}
        ]})
        .to_string()
    }
    #[test]
    fn plays_canonical_target_on_local_desktop_without_transfer_when_already_active() {
        let mut calls = Vec::new();
        play_with(
            "https://open.spotify.com/track/4LhgwcTWwJQc6DFTkLXVEc?si=test",
            |args| {
                calls.push(args.iter().map(|s| s.to_string()).collect::<Vec<_>>());
                Ok(if calls.len() == 1 {
                    devices("local")
                } else {
                    String::new()
                })
            },
        )
        .unwrap();
        assert_eq!(
            calls,
            vec![
                vec!["devices", "list", "--format", "json"],
                vec!["play", URI, "--format", "json"]
            ]
        );
    }
    #[test]
    fn leaves_remote_playback_on_the_selected_device() {
        let mut calls = Vec::new();
        let error = play_with(URI, |args| {
            calls.push(args.iter().map(|s| s.to_string()).collect::<Vec<_>>());
            Ok(devices("remote"))
        })
        .unwrap_err();
        assert!(error.to_string().contains("başka bir cihazda"));
        assert_eq!(calls, [vec!["devices", "list", "--format", "json"]]);
    }
    #[test]
    fn an_idle_spotify_starts_on_this_mac() {
        let only_mac = r#"{"devices":[{"device_id":"local","is_self":true}]}"#;
        // Spotify 1.3.11 sends an empty string when nothing is active.
        let empty = r#"{"active_device_id":"","devices":[{"device_id":"local","is_self":true}]}"#;
        let null = r#"{"active_device_id":null,"devices":[{"device_id":"local","is_self":true}]}"#;
        let plain = vec!["play", URI, "--format", "json"];
        let explicit = [plain.clone(), vec!["--device", "local"]].concat();
        for (list, expected) in [
            (only_mac.to_string(), &plain),
            (empty.to_string(), &plain),
            (null.to_string(), &plain),
            // Name this Mac so an idle phone or speaker cannot be picked instead.
            (devices(""), &explicit),
        ] {
            let mut calls = Vec::new();
            play_with(URI, |args| {
                calls.push(args.iter().map(|s| s.to_string()).collect::<Vec<_>>());
                Ok(if calls.len() == 1 {
                    list.clone()
                } else {
                    String::new()
                })
            })
            .unwrap();
            assert_eq!(&calls[1], expected);
        }
    }
    #[test]
    fn invalid_or_missing_or_ambiguous_local_device_fails_closed() {
        for json in [
            "{}",
            "not json",
            r#"{"devices":[]}"#,
            r#"{"devices":[{"device_id":"remote","is_self":false}]}"#,
            r#"{"devices":[{"device_id":"--bad","is_self":true}]}"#,
            r#"{"devices":[{"device_id":"x","is_self":true},{"device_id":"y","is_self":true}]}"#,
        ] {
            let mut calls = 0;
            assert!(play_with(URI, |_| {
                calls += 1;
                Ok(json.into())
            })
            .is_err());
            assert_eq!(calls, 1);
        }
    }
    #[test]
    fn queueing_is_confirmed_by_reading_the_queue_back() {
        let list = |uids: &[&str]| {
            serde_json::json!({"next_tracks": uids.iter().map(|uid|
                serde_json::json!({"uri": URI, "uid": uid})).collect::<Vec<_>>()})
            .to_string()
        };
        for accepted in [true, false] {
            let mut added = false;
            let result = queue_with(URI, |args| {
                Ok(match args[..2] {
                    ["devices", "list"] => devices("local"),
                    ["queue", "list"] if added && accepted => list(&["new", "old"]),
                    ["queue", "list"] => list(&["old"]),
                    ["queue", "add"] => {
                        assert_eq!(args[2..], [URI]);
                        added = true;
                        // Also what the tool prints when Spotify ignores the request.
                        "Added to queue".into()
                    }
                    _ => panic!("unexpected {args:?}"),
                })
            });
            assert!(added);
            assert_eq!(result.is_ok(), accepted);
        }
    }
    #[test]
    fn upcoming_songs_come_with_covers_when_spotify_has_them() {
        let other = "spotify:track:1301WleyT98MSxVHPZCA6M";
        let track = |uri: &str, name: &str| serde_json::json!({"uri": uri, "uid": "u", "name": name, "artist": "Band", "provider": "context"});
        let list = serde_json::json!({"currently_playing": track(URI, "Now"), "next_tracks": [
            track(URI, "Next"), track(other, "Later"),
            track("spotify:episode:4LhgwcTWwJQc6DFTkLXVEc", "Podcast"), track("spotify:delimiter", ""),
        ], "revision": 1})
        .to_string();
        let covers = serde_json::json!({"entities": [
            {"uri": URI, "image_url": "https://i.scdn.co/image/next"},
            {"uri": other, "image_url": "https://evil.test/x"},
        ]})
        .to_string();
        for details in [Some(covers), None] {
            let found = upcoming_with(|args| match args[0] {
                "queue" => {
                    assert_eq!(args, ["queue", "list", "--format", "json"]);
                    Ok(list.clone())
                }
                "lookup" => {
                    assert_eq!(args, ["lookup", URI, other, "--format", "json"]);
                    details.clone().ok_or_else(|| err("offline"))
                }
                _ => panic!("only reads: {args:?}"),
            })
            .unwrap();
            let songs: Vec<_> = found
                .iter()
                .map(|s| (&*s.title, &*s.artist, &*s.url))
                .collect();
            assert_eq!(songs, [("Next", "Band", URI), ("Later", "Band", other)]);
            assert_eq!(found[0].cover.is_some(), details.is_some());
            assert_eq!(found[1].cover, None);
            // Both places have the same name here.
            assert!(found.iter().all(|song| song.entry.is_empty()));
        }
        let named = list.replacen(r#""uid":"u""#, r#""uid":"now""#, 1);
        let named = named.replacen(r#""uid":"u""#, r#""uid":"q1""#, 1);
        let found = upcoming_with(|args| match args[0] {
            "queue" => Ok(named.clone()),
            _ => Err(err("offline")),
        });
        let entries: Vec<_> = found.unwrap().into_iter().map(|s| s.entry).collect();
        assert_eq!(entries, ["q1", "u"]);
        assert!(upcoming_with(|_| Ok("{}".into())).is_err());
    }
    #[test]
    fn suggestions_take_turns_between_the_users_own_mixes() {
        let id = |mix: usize, song: usize| format!("spotify:track:{mix}{song:021}");
        let mix = |number: usize| format!("spotify:playlist:37i9dQZF1E3{number:011}");
        let read = |round: usize, broken: Option<usize>| {
            suggestions_with(round, |args| match args[0] {
                "search" => Ok(serde_json::json!({"playlists": [
                    {"uri": mix(2), "name": "Daily Mix 2"},
                    {"uri": "spotify:playlist:1ksLmGktmOr1ksLmGktmOr", "name": "Daily Mix 1"},
                    {"uri": mix(1), "name": "Daily Mix 1"},
                    {"uri": mix(3), "name": "This Is Someone"},
                ]})
                .to_string()),
                "playlist" => {
                    assert_eq!(args[1], "get");
                    let number = if args[2] == mix(1) { 1 } else { 2 };
                    assert_eq!(args[2], mix(number));
                    if broken.is_some_and(|broken| broken == number || broken == 0) {
                        return Err(err("offline"));
                    }
                    let tracks: Vec<_> = (0..if number == 1 { 30 } else { 3 })
                        .map(|song| {
                            serde_json::json!({"uri": id(number, song),
                            "name": format!("{number}-{song}"), "artists": ["Band", "Guest"]})
                        })
                        .collect();
                    Ok(serde_json::json!({"name": "", "tracks": tracks}).to_string())
                }
                "lookup" => Ok(serde_json::json!({"entities": [
                    {"uri": id(1, 0), "image_url": "https://i.scdn.co/image/a"}]})
                .to_string()),
                _ => panic!("only reads: {args:?}"),
            })
        };
        let titles = |songs: &[SavedMusic]| -> Vec<String> {
            songs
                .iter()
                .take(8)
                .map(|song| song.title.clone())
                .collect()
        };
        let songs = read(0, None).unwrap();
        assert_eq!(songs.len(), 20);
        assert_eq!(
            titles(&songs),
            ["1-0", "2-0", "1-1", "2-1", "1-2", "2-2", "1-3", "1-4"]
        );
        assert_eq!(songs[0].artist, "Band, Guest");
        assert!(songs[0].cover.is_some() && songs[1].cover.is_none());
        // Later rounds begin further down and start again at the end.
        assert_eq!(titles(&read(1, None).unwrap())[..3], ["1-4", "2-1", "1-5"]);
        assert_eq!(read(usize::MAX, None).unwrap().len(), 20);
        // One mix is enough; none that can be read is an error, unlike having none.
        assert_eq!(titles(&read(0, Some(2)).unwrap())[..2], ["1-0", "1-1"]);
        assert!(read(0, Some(0)).is_err());
        let none = suggestions_with(0, |args| {
            assert_eq!(args[0], "search");
            Ok(r#"{"playlists": []}"#.into())
        });
        assert!(none.unwrap().is_empty());
    }
    /// Reads the signed-in user's mixes and prints only how many songs there are.
    #[test]
    #[ignore = "needs a running, signed-in Spotify"]
    fn real_suggestions() {
        let started = std::time::Instant::now();
        let songs = suggestions(false).unwrap();
        let others = suggestions(true).unwrap();
        let known = others
            .iter()
            .filter(|o| songs.iter().any(|s| s.url == o.url));
        println!("{} of the next {} were known", known.count(), others.len());
        let covers = songs.iter().filter(|song| song.cover.is_some()).count();
        println!(
            "{} songs, {covers} covers, {:?}",
            songs.len(),
            started.elapsed()
        );
        assert!(!songs.is_empty());
    }
    /// Spotify's queue as `a b c`, with the current song first.
    fn edited(queue: &str, entry: &str, edit: QueueEdit, obeys: bool) -> (Result<()>, String) {
        let mut songs: Vec<String> = queue.split(' ').map(str::to_owned).collect();
        let result = edit_queue_with(entry, &edit, |args| {
            let place = |index: usize| args[index].parse::<usize>().unwrap() + 1;
            match args {
                ["devices", ..] => return Ok(devices("local")),
                ["queue", "list", ..] => {
                    let song = |uid: &String| serde_json::json!({"uri": format!("spotify:track:{uid}"), "uid": uid});
                    return Ok(serde_json::json!({"currently_playing": song(&songs[0]),
                        "next_tracks": songs[1..].iter().map(song).collect::<Vec<_>>()})
                    .to_string());
                }
                _ if !obeys => {}
                ["queue", "move", ..] => {
                    let song = songs.remove(place(2));
                    songs.insert(place(3), song);
                }
                ["queue", "remove", _] => drop(songs.remove(place(2))),
                ["next"] => drop(songs.remove(0)),
                _ => panic!("unexpected {args:?}"),
            }
            Ok("OK".into())
        });
        (result, songs.join(" "))
    }
    #[test]
    fn queue_changes_are_confirmed_by_reading_the_queue_back() {
        let after = |entry: &str| QueueEdit::Move {
            after: Some(entry.into()),
        };
        for (entry, edit, expected) in [
            ("a", after("c"), "now b c a d"),
            ("d", after("a"), "now a d b c"),
            ("c", QueueEdit::Move { after: None }, "now c a b d"),
            // It was above the song when the user let go, and has started since.
            ("c", after("now"), "now c a b d"),
            ("b", after("a"), "now a b c d"),
            ("b", QueueEdit::Remove, "now a c d"),
            ("d", QueueEdit::Remove, "now a b c"),
            // The songs in between are kept.
            ("c", QueueEdit::Play, "c a b d"),
            ("a", QueueEdit::Play, "a b c d"),
        ] {
            let (result, queue) = edited("now a b c d", entry, edit, true);
            result.unwrap();
            assert_eq!(queue, expected);
        }
        for (queue, entry, edit) in [
            ("now a b", "b", QueueEdit::Remove),
            ("now a b", "b", QueueEdit::Play),
            ("now a b", "a", QueueEdit::Play),
            ("now a b", "a", after("b")),
        ] {
            assert!(edited(queue, entry, edit, false).0.is_err());
        }
        for (queue, entry, edit) in [
            ("now a b", "gone", QueueEdit::Remove),
            ("now a b", "now", QueueEdit::Play),
            ("now a b", "a", after("gone")),
            // Two places that cannot be told apart.
            ("now a b a", "a", QueueEdit::Remove),
        ] {
            let (result, unchanged) = edited(queue, entry, edit, true);
            assert!(result.is_err());
            assert_eq!(unchanged, queue);
        }
        assert!(edit_queue_with("a", &QueueEdit::Play, |args| {
            assert_eq!(args[0], "devices");
            Ok(devices("remote"))
        })
        .is_err());
    }
    #[test]
    fn the_queue_never_changes_on_another_device_or_for_a_list() {
        for device in ["remote", ""] {
            assert!(queue_with(URI, |args| {
                assert_eq!(args[0], "devices");
                Ok(devices(device))
            })
            .is_err());
        }
        let playlist = "spotify:playlist:37i9dQZF1DWZeKCadgRdKQ";
        assert!(queue_with(playlist, |_| panic!("must not execute")).is_err());
        assert!(set_liked_with(playlist, true, |_| panic!("must not execute")).is_err());
    }
    #[test]
    fn likes_are_read_and_confirmed_for_the_exact_track() {
        let contains = |liked: bool| serde_json::json!({"contains": {URI: liked}}).to_string();
        assert!(liked_with(URI, &mut |_| Ok(contains(true))).unwrap());
        assert!(liked_with(URI, &mut |_| Ok(r#"{"contains":{}}"#.into())).is_err());
        for (liked, verb) in [(true, "add"), (false, "remove")] {
            let mut calls = Vec::new();
            set_liked_with(URI, liked, |args| {
                calls.push(args[1].to_string());
                Ok(contains(liked))
            })
            .unwrap();
            assert_eq!(calls, [verb, "contains"]);
        }
        assert!(set_liked_with(URI, true, |_| Ok(contains(false))).is_err());
    }
    #[test]
    fn only_playlists_the_user_can_change_are_offered() {
        let list = |id: &str, name: &str| serde_json::json!({"uri": format!("spotify:playlist:{id}"), "name": name});
        let found = playlists_with(URI, |args| match args[..2] {
            ["library", "list"] => Ok(serde_json::json!({"items": [
                list("mine", "Mine"), list("gone", ""), list("theirs", "Theirs"),
                list("broken", "Broken"), list("shared", "Shared"),
            ]})
            .to_string()),
            _ => match args[2].rsplit(':').next().unwrap() {
                "mine" => Ok(
                    serde_json::json!({"name":"Mine","is_owned":true,"tracks":[{"uri":URI}]})
                        .to_string(),
                ),
                "theirs" => Ok(r#"{"name":"Theirs","is_owned":false,"tracks":[]}"#.into()),
                "shared" => Ok(r#"{"name":"Shared","collaborative":true}"#.into()),
                "broken" => Err(err("client connection failed")),
                other => panic!("unexpected playlist {other}"),
            },
        })
        .unwrap();
        let names: Vec<_> = found.iter().map(|p| (p.title.as_str(), p.saved)).collect();
        assert_eq!(names, [("Mine", true), ("Shared", false)]);
        assert!(playlists_with(URI, |args| if args[0] == "library" {
            Ok(serde_json::json!({"items": [list("a", "A")]}).to_string())
        } else {
            Err(err("offline"))
        })
        .is_err());
    }
    #[test]
    fn the_library_keeps_its_order_and_only_what_can_be_played() {
        let id = |c: &str| c.repeat(22);
        let library = serde_json::json!({"items": [
            {"uri": format!("spotify:playlist:{}", id("a")), "name": "Road Trip", "artists": []},
            {"uri": format!("spotify:show:{}", id("b")), "name": "A podcast"},
            {"uri": format!("spotify:playlist:{}", id("c")), "name": ""},
            {"uri": format!("spotify:album:{}", id("d")), "name": "Quiet Harbor", "artists": ["Example Trio"]},
        ]})
        .to_string();
        let read = |lookup: Result<String>| {
            let lookup = std::cell::Cell::new(Some(lookup));
            collection_with(|args| match args[0] {
                "library" => Ok(library.clone()),
                "lookup" => {
                    assert_eq!(args.len(), 5, "only playlists and albums are looked up");
                    lookup.take().unwrap()
                }
                other => panic!("unexpected command {other}"),
            })
            .unwrap()
        };
        let found = read(Ok(serde_json::json!({"entities": [
            {"uri": format!("spotify:playlist:{}", id("a")), "contributors": [{"name": "Alex"}],
                "image_url": "https://mosaic.scdn.co/300/abc"},
            {"uri": format!("spotify:album:{}", id("d")), "contributors": [{"name": "Label"}],
                "image_url": "https://evil.test/x"},
        ]})
        .to_string()));
        let shown: Vec<_> = found
            .iter()
            .map(|item| {
                (
                    item.title.as_str(),
                    item.artist.as_str(),
                    item.cover.is_some(),
                )
            })
            .collect();
        assert_eq!(
            shown,
            [
                ("Road Trip", "Alex", true),
                ("Quiet Harbor", "Example Trio", false)
            ]
        );
        // Without the details, the names are still there to choose from.
        assert_eq!(read(Err(err("offline"))).len(), 2);
        assert!(collection_with(|_| Err(err("offline"))).is_err());
    }
    #[test]
    fn saving_adds_once_and_is_read_back() {
        const LIST: &str = "spotify:playlist:37i9dQZF1DWZeKCadgRdKQ";
        let save = |present: bool, works: bool| {
            let added = std::cell::Cell::new(0);
            let result = save_with(URI, LIST, |args| {
                if args[1] == "add" {
                    assert_eq!(args[2..], [LIST, URI]);
                    added.set(added.get() + 1);
                    return Ok("Added".into());
                }
                let holds = present || (works && added.get() > 0);
                let tracks = if holds {
                    vec![serde_json::json!({"uri": URI})]
                } else {
                    vec![]
                };
                Ok(serde_json::json!({"name": "Mine", "tracks": tracks}).to_string())
            });
            (result.is_ok(), added.get())
        };
        assert_eq!(save(false, true), (true, 1));
        assert_eq!(save(false, false), (false, 1));
        assert_eq!(save(true, true), (false, 0));
        assert!(save_with(URI, URI, |_| panic!("must not execute")).is_err());
        assert!(save_with(LIST, LIST, |_| panic!("must not execute")).is_err());
    }
    #[test]
    fn invalid_uri_does_not_run_any_process() {
        assert!(play_with("https://example.com/track/x", |_| panic!(
            "must not execute"
        ))
        .is_err());
    }
    #[test]
    fn command_errors_stop_without_url_or_apple_event_fallback() {
        for fail_at in 1..=2 {
            let mut calls = 0;
            let error = play_with(URI, |_| {
                calls += 1;
                if calls == fail_at {
                    return Err(err("timeout / permission / exit failure"));
                }
                Ok(devices("local"))
            })
            .unwrap_err();
            assert!(error.to_string().contains("timeout"));
            assert_eq!(calls, fail_at);
        }
    }
    #[test]
    fn unexpected_success_output_is_not_a_play_acknowledgement() {
        let mut calls = 0;
        assert!(play_with(URI, |_| {
            calls += 1;
            Ok(if calls == 1 {
                devices("local")
            } else {
                r#"{"error":"not logged in"}"#.into()
            })
        })
        .is_err());
        assert_eq!(calls, 2);
    }
}
