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

#[derive(Debug, Serialize)]
pub struct Track {
    title: String,
    artist: String,
    pub url: String,
    #[serde(skip)]
    pub cover: Option<String>,
}

pub fn search(settings: &Settings, source: Source, query: &str) -> Result<Vec<Track>> {
    let query = query.trim();
    if !(2..=120).contains(&query.chars().count()) || query.chars().any(char::is_control) {
        return Err(err("Arama için 2–120 karakter gir."));
    }
    // Never redirect a stale search to a different service.
    match source {
        Source::YoutubeMusic
            if settings.provider == Provider::System
                && settings.target_player == "browser:music.youtube.com" =>
        {
            youtube(query, settings.language)
        }
        Source::Spotify if settings.targets_spotify() => {
            if settings.provider == Provider::Spotify && settings.spotify_web {
                return spotify_tracks(&crate::spotify::search(
                    &settings.spotify_client_id,
                    query,
                )?);
            }
            #[cfg(target_os = "macos")]
            {
                let raw = crate::spotify_desktop::search(query)?;
                spotify_tracks(&serde_json::from_str(&raw).map_err(|_| err(INVALID))?)
            }
            #[cfg(not(target_os = "macos"))]
            Err(err(
                "Şarkı aramak için Ayarlar’dan Spotify Web API’yi etkinleştirip hesabını bağla.",
            ))
        }
        _ => Err(err("Arama için önce müzik kaynağını Ayarlar’da kaydet.")),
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
        if let Some(id) = image.strip_prefix("spotify:image:") {
            if id.len() == 40 && id.bytes().all(|b| b.is_ascii_hexdigit()) {
                return Some(format!("https://i.scdn.co/image/{id}"));
            }
        } else if artwork::allowed_url(image) {
            return Some(image.to_owned());
        }
    }
    thumbnail(&item["album"]["images"])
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

fn spotify_tracks(response: &Value) -> Result<Vec<Track>> {
    // CLI returns tracks[] with artist strings, Web API returns tracks.items[] with objects.
    let rows = response["tracks"]
        .as_array()
        .or_else(|| response["tracks"]["items"].as_array())
        .ok_or_else(|| err(INVALID))?;
    collect(rows.iter(), |item| {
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

fn youtube(query: &str, language: Language) -> Result<Vec<Track>> {
    // Public WEB_REMIX song filter. No cookies, browser session, API key or tab navigation.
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
            "params": "EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"
        }))
        .send().map_err(|_| err(YOUTUBE_ERROR))?;
    if !response.status().is_success() {
        return Err(err(YOUTUBE_ERROR));
    }
    let data: Value = serde_json::from_reader(std::io::BufReader::new(response.take(1024 * 1024)))
        .map_err(|_| err(INVALID))?;
    youtube_tracks(&data)
}

fn youtube_tracks(response: &Value) -> Result<Vec<Track>> {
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
    collect(shelves.flatten(), |row| {
        let item = &row["musicResponsiveListItemRenderer"];
        let id = item["playlistItemData"]["videoId"].as_str()?;
        if id.len() != 11
            || !id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
        {
            return None;
        }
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
            format!("https://music.youtube.com/watch?v={id}"),
            thumbnail(&item["thumbnail"]["musicThumbnailRenderer"]["thumbnail"]["thumbnails"]),
        )
    })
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
        let items = youtube_tracks(&response).unwrap();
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
        assert!(youtube_tracks(&json!({})).is_err());
    }

    #[test]
    fn rejects_stale_source_and_bad_search_terms_before_io() {
        let settings = Settings::default();
        assert!(search(&settings, Source::YoutubeMusic, "song").is_err());
        for q in ["  a ", "a\nb", &"a".repeat(121)] {
            assert!(search(&settings, Source::Spotify, q).is_err());
        }
        let settings = Settings {
            provider: Provider::System,
            target_player: "browser:music.youtube.com".into(),
            ..settings
        };
        assert!(search(&settings, Source::Spotify, "song").is_err());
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
        let tracks = search(settings, source, "Oasis Wonderwall").unwrap();
        assert!(!tracks.is_empty() && tracks.len() <= LIMIT);
        let cover = tracks[0].cover.as_deref().expect("missing cover");
        assert!(artwork::search_cover(cover).is_some_and(|image| image.starts_with("data:image/")));
        assert!(tracks
            .iter()
            .all(|t| config::target_for_settings(&t.url, settings)));
        assert!(tracks
            .iter()
            .any(|t| t.title.to_lowercase().contains("wonderwall")
                && t.artist.to_lowercase().contains("oasis")));
    }
}
