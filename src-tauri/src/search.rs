//! Read-only catalogue lookups run independently of the playback worker.
use crate::{artwork, config, model::*};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{collections::HashSet, io::Read, time::Duration};

const LIMIT: usize = 8;
const INVALID: &str = "Şarkı arama yanıtı okunamadı. Müzik bağlantısını yapıştırabilirsin.";
const YOUTUBE_ERROR: &str =
    "YouTube Music’te arama yapılamadı. Bağlantını kontrol edip tekrar dene.";

#[derive(Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Source {
    Spotify,
    YoutubeMusic,
}

#[derive(Clone, Copy, Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    #[default]
    Track,
    Playlist,
}
impl Kind {
    fn name(self) -> &'static str {
        match self {
            Self::Track => "track",
            Self::Playlist => "playlist",
        }
    }
}

/// The searchable catalogue of the committed player, if it has one.
pub fn source(settings: &Settings) -> Option<Source> {
    if settings.targets_spotify() {
        Some(Source::Spotify)
    } else if settings.provider == Provider::System
        && settings.target_player == "browser:music.youtube.com"
    {
        Some(Source::YoutubeMusic)
    } else {
        None
    }
}

/// A song, or a playlist whose `artist` is its owner.
#[derive(Debug, Serialize)]
pub struct Track {
    title: String,
    artist: String,
    pub url: String,
    #[serde(skip)]
    pub cover: Option<String>,
}

pub fn search(settings: &Settings, source: Source, kind: Kind, query: &str) -> Result<Vec<Track>> {
    let query = query.trim();
    if !(2..=120).contains(&query.chars().count()) || query.chars().any(char::is_control) {
        return Err(err("Arama için 2–120 karakter gir."));
    }
    // Never redirect a stale search to a different service.
    if self::source(settings) != Some(source) {
        return Err(err("Arama için önce müzik kaynağını Ayarlar’da kaydet."));
    }
    match source {
        Source::YoutubeMusic => youtube(query, kind, settings.language),
        Source::Spotify => {
            if settings.provider == Provider::Spotify && settings.spotify_web {
                return spotify_results(
                    &crate::spotify::search(&settings.spotify_client_id, query, kind.name())?,
                    kind,
                );
            }
            #[cfg(target_os = "macos")]
            {
                let raw = crate::spotify_desktop::search(query, kind.name())?;
                spotify_results(&serde_json::from_str(&raw).map_err(|_| err(INVALID))?, kind)
            }
            #[cfg(not(target_os = "macos"))]
            Err(err(
                "Şarkı aramak için Ayarlar’dan Spotify Web API’yi etkinleştirip hesabını bağla.",
            ))
        }
    }
}

fn collect<'a>(
    rows: impl Iterator<Item = &'a Value>,
    parse: fn(&Value) -> Option<Track>,
) -> Result<Vec<Track>> {
    let mut seen = HashSet::new();
    let mut any = false;
    let tracks: Vec<_> = rows
        .inspect(|_| any = true)
        .filter_map(parse)
        .filter(|track| seen.insert(track.url.clone()))
        .take(LIMIT)
        .collect();
    if any && tracks.is_empty() {
        return Err(err(INVALID));
    }
    Ok(tracks)
}

// Prefer a compact rendition with enough pixels for a 40pt Retina thumbnail.
fn thumbnail(images: &Value) -> Option<String> {
    images
        .as_array()?
        .iter()
        .filter_map(|image| {
            let url = image["url"].as_str().filter(|s| artwork::allowed_url(s))?;
            let width = image["width"].as_u64().unwrap_or(0);
            Some((width.abs_diff(96), url))
        })
        .min_by_key(|(distance, _)| *distance)
        .map(|(_, url)| url.to_owned())
}

fn spotify_cover(item: &Value) -> Option<String> {
    if let Some(image) = item["image"].as_str() {
        // Playlists without their own cover list four album images. Use the first.
        let id = image.strip_prefix("spotify:image:").or_else(|| {
            image
                .strip_prefix("spotify:mosaic:")
                .and_then(|ids| ids.split(':').next())
        });
        if let Some(id) = id {
            if id.len() == 40 && id.bytes().all(|b| b.is_ascii_hexdigit()) {
                return Some(format!("https://i.scdn.co/image/{id}"));
            }
        } else if artwork::allowed_url(image) {
            return Some(image.to_owned());
        }
    }
    thumbnail(&item["album"]["images"]).or_else(|| thumbnail(&item["images"]))
}

fn track(title: &str, artist: String, url: String, cover: Option<String>) -> Option<Track> {
    let title = title.trim();
    if title.is_empty() || title.chars().chain(artist.chars()).any(char::is_control) {
        return None;
    }
    Some(Track {
        title: title.chars().take(120).collect(),
        artist: artist.trim().chars().take(120).collect(),
        url,
        cover,
    })
}

fn spotify_results(response: &Value, kind: Kind) -> Result<Vec<Track>> {
    match kind {
        Kind::Track => spotify_tracks(response),
        Kind::Playlist => spotify_playlists(response),
    }
}

// CLI returns the rows directly, Web API under items. It uses null for unavailable playlists.
fn spotify_rows<'a>(response: &'a Value, key: &str) -> Result<impl Iterator<Item = &'a Value>> {
    let rows = &response[key];
    Ok(rows
        .as_array()
        .or_else(|| rows["items"].as_array())
        .ok_or_else(|| err(INVALID))?
        .iter()
        .filter(|row| !row.is_null()))
}

fn spotify_playlists(response: &Value) -> Result<Vec<Track>> {
    collect(spotify_rows(response, "playlists")?, |item| {
        let uri = config::spotify_uri(item["uri"].as_str()?).ok()?;
        let id = uri.strip_prefix("spotify:playlist:")?;
        let owner = item["author"]
            .as_str()
            .or_else(|| item["owner"]["display_name"].as_str());
        track(
            item["name"].as_str()?,
            owner.unwrap_or_default().to_owned(),
            format!("https://open.spotify.com/playlist/{id}"),
            spotify_cover(item),
        )
    })
}

fn spotify_tracks(response: &Value) -> Result<Vec<Track>> {
    // CLI lists artists as strings, Web API as objects.
    collect(spotify_rows(response, "tracks")?, |item| {
        let uri = item["uri"].as_str()?;
        let id = uri.strip_prefix("spotify:track:")?;
        if id.len() != 22 {
            return None;
        }
        config::spotify_uri(uri).ok()?;
        let artist = item["artists"]
            .as_array()?
            .iter()
            .filter_map(|a| a.as_str().or_else(|| a["name"].as_str()))
            .collect::<Vec<_>>()
            .join(", ");
        track(
            item["name"].as_str()?,
            artist,
            format!("https://open.spotify.com/track/{id}"),
            spotify_cover(item),
        )
    })
}

fn youtube(query: &str, kind: Kind, language: Language) -> Result<Vec<Track>> {
    let filter = match kind {
        Kind::Track => "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D",
        Kind::Playlist => "EgeKAQQoAEABagoQAxAEEAkQChAF",
    };
    // Public WEB_REMIX song and playlist filters. No cookies, browser session, API key or tab navigation.
    let response = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(8))
        .connect_timeout(Duration::from_secs(3))
        .redirect(reqwest::redirect::Policy::none())
        .build().map_err(|_| err(YOUTUBE_ERROR))?
        .post("https://music.youtube.com/youtubei/v1/search?prettyPrint=false")
        .header("Origin", "https://music.youtube.com")
        .json(&json!({
            "context": {"client": {"clientName": "WEB_REMIX", "clientVersion": "1.20261213.01.00", "hl": language}},
            "query": query,
            "params": filter
        }))
        .send().map_err(|_| err(YOUTUBE_ERROR))?;
    if !response.status().is_success() {
        return Err(err(YOUTUBE_ERROR));
    }
    let data: Value = serde_json::from_reader(std::io::BufReader::new(response.take(1024 * 1024)))
        .map_err(|_| err(INVALID))?;
    youtube_results(&data, kind)
}

// An ID must not smuggle in further playback parameters.
fn youtube_id(id: &str) -> Option<&str> {
    id.bytes()
        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
        .then_some(id)
}

fn youtube_track_url(item: &Value) -> Option<String> {
    let id = youtube_id(item["playlistItemData"]["videoId"].as_str()?)?;
    config::youtube_music_uri(&format!("https://music.youtube.com/watch?v={id}")).ok()
}

fn youtube_playlist_url(item: &Value) -> Option<String> {
    let id = item["navigationEndpoint"]["browseEndpoint"]["browseId"]
        .as_str()?
        .strip_prefix("VL")
        .and_then(youtube_id)?;
    config::youtube_music_uri(&format!("https://music.youtube.com/playlist?list={id}")).ok()
}

fn youtube_results(response: &Value, kind: Kind) -> Result<Vec<Track>> {
    let sections = response.pointer("/contents/tabbedSearchResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
        .and_then(Value::as_array).ok_or_else(|| err(INVALID))?;
    let mut shelves = sections
        .iter()
        .filter_map(|section| section["musicShelfRenderer"]["contents"].as_array())
        .peekable();
    if shelves.peek().is_none()
        && !sections.iter().any(|s| {
            s.get("messageRenderer").is_some() || s.get("musicNoResultsRenderer").is_some()
        })
    {
        return Err(err(INVALID));
    }
    let parse: fn(&Value) -> Option<Track> = match kind {
        Kind::Track => |row| youtube_row(row, youtube_track_url),
        Kind::Playlist => |row| youtube_row(row, youtube_playlist_url),
    };
    collect(shelves.flatten(), parse)
}

fn youtube_row(row: &Value, target: fn(&Value) -> Option<String>) -> Option<Track> {
    let item = &row["musicResponsiveListItemRenderer"];
    let url = target(item)?;
    let columns = &item["flexColumns"];
    let title = columns[0]
        .pointer("/musicResponsiveListItemFlexColumnRenderer/text/runs/0/text")?
        .as_str()?;
    let artist = columns[1]
        .pointer("/musicResponsiveListItemFlexColumnRenderer/text/runs")?
        .as_array()?
        .iter()
        .filter_map(|run| run["text"].as_str())
        .take_while(|s| !s.contains('•'))
        .collect::<String>();
    track(
        title,
        artist,
        url,
        thumbnail(&item["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"]),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn spotify_normalizes_both_formats_and_rejects_invalid_ids() {
        let good = json!({"uri":"spotify:track:1234567890123456789012","name":"Song","artists":["One","Two"]});
        let mut bad = good.clone();
        bad["uri"] = json!("spotify:album:1234567890123456789012");
        let items = spotify_tracks(&json!({"tracks":[bad,good,good]})).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].artist, "One, Two");
        assert_eq!(
            items[0].url,
            "https://open.spotify.com/track/1234567890123456789012"
        );
        let mut web = good.clone();
        web["artists"] = json!([{"name":"One"},{"name":"Two"}]);
        let items = spotify_tracks(&json!({"tracks":{"items":[web]}})).unwrap();
        assert_eq!(items[0].artist, "One, Two");
        assert!(spotify_tracks(&json!({"tracks":[]})).unwrap().is_empty());
        assert!(spotify_tracks(&json!({"tracks":[bad]})).is_err());
        assert!(spotify_tracks(&json!({})).is_err());
    }

    #[test]
    fn spotify_playlists_accept_both_formats_and_name_their_owner() {
        let id = "1234567890123456789012";
        let image = "0123456789abcdef0123456789abcdef01234567";
        let cli = json!({"uri":format!("spotify:playlist:{id}"),"name":"Mix","author":"Baha",
            "image":format!("spotify:mosaic:{image}:{image}:{image}:{image}")});
        let web = json!({"uri":format!("spotify:playlist:{id}"),"name":"Mix","owner":{"display_name":"Baha"},
            "images":[{"url":"https://i.scdn.co/image/cover","width":null}]});
        let song = json!({"uri":format!("spotify:track:{id}"),"name":"Song"});
        for (response, cover) in [
            (json!({"tracks":[],"playlists":[song, cli]}), image),
            (json!({"playlists":{"items":[null, web]}}), "cover"),
        ] {
            let items = spotify_results(&response, Kind::Playlist).unwrap();
            assert_eq!(items.len(), 1);
            assert_eq!(
                (items[0].title.as_str(), items[0].artist.as_str()),
                ("Mix", "Baha")
            );
            assert_eq!(
                items[0].url,
                format!("https://open.spotify.com/playlist/{id}")
            );
            assert_eq!(
                items[0].cover,
                Some(format!("https://i.scdn.co/image/{cover}"))
            );
        }
        assert!(
            spotify_results(&json!({"playlists":{"items":[null]}}), Kind::Playlist)
                .unwrap()
                .is_empty()
        );
    }

    #[test]
    fn youtube_playlists_use_their_own_identifier() {
        let row = |id: &str| {
            json!({"musicResponsiveListItemRenderer":{
                "navigationEndpoint":{"browseEndpoint":{"browseId":id}},
                "thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[
                    {"width":192,"url":"https://yt3.ggpht.com/cover"}
                ]}}},
                "flexColumns":[
                  {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Rock"}]}}},
                  {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Owner"},{"text":" • "},{"text":"53 songs"}]}}}
                ]
            }})
        };
        let response = json!({"contents":{"tabbedSearchResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[
            {"musicShelfRenderer":{"contents":[row("MPREb_album"),row("VLPL1&index=2"),row("VLPL_abc-1")]}}
        ]}}}}]}}});
        let items = youtube_results(&response, Kind::Playlist).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(
            items[0].url,
            "https://music.youtube.com/playlist?list=PL_abc-1"
        );
        assert_eq!(items[0].artist, "Owner");
        assert!(items[0].cover.is_some());
    }

    #[test]
    fn cover_formats_are_bounded_and_do_not_expose_cdn_urls_in_search_results() {
        let id = "0123456789abcdef0123456789abcdef01234567";
        let cli = json!({"image":format!("spotify:image:{id}")});
        assert_eq!(
            spotify_cover(&cli),
            Some(format!("https://i.scdn.co/image/{id}"))
        );
        for image in [
            "spotify:image:short",
            "spotify:image:../../",
            "https://example.org/x",
            "data:image/jpeg;base64,abcd",
        ] {
            assert!(spotify_cover(&json!({"image":image})).is_none());
        }
        let web = json!({"album":{"images":[
            {"url":"https://i.scdn.co/image/large","width":640},
            {"url":"https://bad.test/x","width":96},
            {"url":"https://i.scdn.co/image/small","width":64}
        ]}});
        assert_eq!(
            spotify_cover(&web).as_deref(),
            Some("https://i.scdn.co/image/small")
        );
        let item = track(
            "Song",
            "Artist".into(),
            "target".into(),
            spotify_cover(&web),
        )
        .unwrap();
        assert!(serde_json::to_value(item).unwrap().get("cover").is_none());
    }

    #[test]
    fn youtube_songs_exclude_album_links_and_untrusted_parameters() {
        let song = |id: &str| {
            json!({"musicResponsiveListItemRenderer":{
                "playlistItemData":{"videoId":id},
                "thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[
                    {"width":60,"url":"https://yt3.googleusercontent.com/small"},
                    {"width":120,"url":"https://yt3.googleusercontent.com/retina"}
                ]}}},
                "flexColumns":[
                  {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Şarkı"}]}}},
                  {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"A"},{"text":" & "},{"text":"B"},{"text":" • "},{"text":"Album"}]}}}
                ]
            }})
        };
        let response = json!({"contents":{"tabbedSearchResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"sectionListRenderer":{"contents":[
            {"musicShelfRenderer":{"contents":[song("invalid&v=x"),song("a12345678_-"),song("a12345678_-")]}}
        ]}}}}]}}});
        let items = youtube_results(&response, Kind::Track).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].title, "Şarkı");
        assert_eq!(
            items[0].cover.as_deref(),
            Some("https://yt3.googleusercontent.com/retina")
        );
        assert_eq!(items[0].artist, "A & B");
        assert_eq!(
            items[0].url,
            "https://music.youtube.com/watch?v=a12345678_-"
        );
        assert!(youtube_results(&json!({}), Kind::Track).is_err());
    }

    #[test]
    fn rejects_stale_source_and_bad_search_terms_before_io() {
        let settings = Settings::default();
        assert!(search(&settings, Source::YoutubeMusic, Kind::Track, "song").is_err());
        for q in ["  a ", "a\nb", &"a".repeat(121)] {
            assert!(search(&settings, Source::Spotify, Kind::Track, q).is_err());
        }
        let settings = Settings {
            provider: Provider::System,
            target_player: "browser:music.youtube.com".into(),
            ..settings
        };
        assert!(search(&settings, Source::Spotify, Kind::Track, "song").is_err());
    }

    #[test]
    #[ignore = "Live, read-only public YouTube Music catalogue request"]
    fn live_youtube() {
        let settings = Settings {
            provider: Provider::System,
            target_player: "browser:music.youtube.com".into(),
            language: Language::Tr,
            ..Settings::default()
        };
        check_live(&settings, Source::YoutubeMusic);
    }

    #[cfg(target_os = "macos")]
    #[test]
    #[ignore = "Live, read-only search in the running Spotify app"]
    fn live_spotify() {
        check_live(&Settings::default(), Source::Spotify);
    }

    fn check_live(settings: &Settings, source: Source) {
        for (kind, query) in [(Kind::Track, "Oasis Wonderwall"), (Kind::Playlist, "rock")] {
            let tracks = search(settings, source, kind, query).unwrap();
            assert!(!tracks.is_empty() && tracks.len() <= LIMIT);
            assert!(tracks
                .iter()
                .all(|t| config::target_for_settings(&t.url, settings)));
            assert!(tracks
                .iter()
                .filter_map(|t| t.cover.as_deref())
                .take(2)
                .any(|url| artwork::search_cover(url)
                    .is_some_and(|image| image.starts_with("data:image/"))));
            match kind {
                Kind::Track => assert!(tracks.iter().any(|t| t
                    .title
                    .to_lowercase()
                    .contains("wonderwall")
                    && t.artist.to_lowercase().contains("oasis"))),
                Kind::Playlist => assert!(tracks.iter().all(|t| t.url.contains("playlist"))),
            }
        }
    }
}
