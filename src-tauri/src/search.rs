//! Read-only catalogue lookups run independently of the playback worker.
use crate::{artwork, config, model::*};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::{collections::HashSet, io::Read, time::Duration};

const LIMIT: usize = 12;
const INVALID: &str = "Şarkı arama yanıtı okunamadı. Müzik bağlantısını yapıştırabilirsin.";
const YOUTUBE_ERROR: &str =
    "YouTube Music’te arama yapılamadı. Bağlantını kontrol edip tekrar dene.";

#[derive(Clone, Copy, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Source {
    Spotify,
    YoutubeMusic,
}

/// What to search for, and what a result is. A result is never `All`.
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    All,
    Track,
    Video,
    Album,
    Playlist,
}
impl Kind {
    /// Spotify's name for the kind. Its search does not return videos.
    fn spotify(self) -> Option<&'static str> {
        match self {
            Self::All => Some("track,album,playlist"),
            Self::Track => Some("track"),
            Self::Album => Some("album"),
            Self::Playlist => Some("playlist"),
            Self::Video => None,
        }
    }
    /// YouTube Music's public filters. Without one it ranks every kind together.
    fn youtube(self) -> Option<&'static str> {
        match self {
            Self::All => None,
            Self::Track => Some("EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D"),
            Self::Video => Some("EgWKAQIQAWoKEAkQBRAKEAMQBA%3D%3D"),
            Self::Album => Some("EgWKAQIYAWoKEAkQBRAKEAMQBA%3D%3D"),
            Self::Playlist => Some("EgeKAQQoAEABagoQAxAEEAkQChAF"),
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

/// A playable result. The `artist` of a video or playlist is its channel or owner.
#[derive(Debug, Serialize)]
pub struct Track {
    kind: Kind,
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
            let Some(types) = kind.spotify() else {
                return Ok(Vec::new());
            };
            if settings.provider == Provider::Spotify && settings.spotify_web {
                return spotify_results(
                    &crate::spotify::search(&settings.spotify_client_id, query, types)?,
                    kind,
                );
            }
            #[cfg(target_os = "macos")]
            {
                let raw = crate::spotify_desktop::search(query, types)?;
                spotify_results(&serde_json::from_str(&raw).map_err(|_| err(INVALID))?, kind)
            }
            #[cfg(not(target_os = "macos"))]
            Err(err(
                "Şarkı aramak için Ayarlar’dan Spotify Web API’yi etkinleştirip hesabını bağla.",
            ))
        }
    }
}

fn collect<T>(
    rows: impl Iterator<Item = T>,
    parse: impl Fn(T) -> Option<Track>,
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

fn track(
    kind: Kind,
    title: &str,
    artist: String,
    url: String,
    cover: Option<String>,
) -> Option<Track> {
    let title = title.trim();
    if title.is_empty() || title.chars().chain(artist.chars()).any(char::is_control) {
        return None;
    }
    Some(Track {
        kind,
        title: title.chars().take(120).collect(),
        artist: artist.trim().chars().take(120).collect(),
        url,
        cover,
    })
}

// CLI returns the rows directly, Web API under items. It uses null for unavailable playlists.
fn spotify_rows(group: &Value) -> Option<impl Iterator<Item = &Value>> {
    let rows = group.as_array().or_else(|| group["items"].as_array())?;
    Some(rows.iter().filter(|row| !row.is_null()))
}

fn spotify_results(response: &Value, requested: Kind) -> Result<Vec<Track>> {
    let mut groups = vec![
        ("tracks", Kind::Track),
        ("albums", Kind::Album),
        ("playlists", Kind::Playlist),
    ];
    groups.retain(|(_, kind)| requested == Kind::All || requested == *kind);
    // The CLI names the groups that match best first. Neither format ranks across groups.
    let order = response["categories_order"].as_array();
    groups.sort_by_key(|(key, _)| {
        order
            .and_then(|names| names.iter().position(|name| name == key))
            .unwrap_or(usize::MAX)
    });
    let mut results = Vec::new();
    for (key, kind) in groups {
        if let Some(rows) = spotify_rows(&response[key]) {
            results.push(collect(rows, |item| spotify_item(item, kind))?);
        }
    }
    if results.is_empty() {
        return Err(err(INVALID));
    }
    // Shorten the longest group first, so that a few albums or playlists always remain.
    while results.iter().map(Vec::len).sum::<usize>() > LIMIT {
        if let Some(longest) = results.iter_mut().max_by_key(|group| group.len()) {
            longest.pop();
        }
    }
    Ok(results.into_iter().flatten().collect())
}

fn spotify_item(item: &Value, kind: Kind) -> Option<Track> {
    let name = kind.spotify()?;
    let uri = config::spotify_uri(item["uri"].as_str()?).ok()?;
    let id = uri.strip_prefix(&format!("spotify:{name}:"))?;
    let artist = if kind == Kind::Playlist {
        item["author"]
            .as_str()
            .or_else(|| item["owner"]["display_name"].as_str())
            .unwrap_or_default()
            .to_owned()
    } else {
        // CLI lists artists as strings, Web API as objects.
        item["artists"]
            .as_array()?
            .iter()
            .filter_map(|a| a.as_str().or_else(|| a["name"].as_str()))
            .collect::<Vec<_>>()
            .join(", ")
    };
    track(
        kind,
        item["name"].as_str()?,
        artist,
        format!("https://open.spotify.com/{name}/{id}"),
        spotify_cover(item),
    )
}

fn youtube(query: &str, kind: Kind, language: Language) -> Result<Vec<Track>> {
    let mut body = json!({
        "context": {"client": {"clientName": "WEB_REMIX", "clientVersion": "1.20261213.01.00", "hl": language}},
        "query": query
    });
    if let Some(filter) = kind.youtube() {
        body["params"] = json!(filter);
    }
    // Public WEB_REMIX search. No cookies, browser session, API key or tab navigation.
    let response = reqwest::blocking::Client::builder()
        .timeout(Duration::from_secs(8))
        .connect_timeout(Duration::from_secs(3))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .map_err(|_| err(YOUTUBE_ERROR))?
        .post("https://music.youtube.com/youtubei/v1/search?prettyPrint=false")
        .header("Origin", "https://music.youtube.com")
        .json(&body)
        .send()
        .map_err(|_| err(YOUTUBE_ERROR))?;
    if !response.status().is_success() {
        return Err(err(YOUTUBE_ERROR));
    }
    let data: Value = serde_json::from_reader(std::io::BufReader::new(response.take(1024 * 1024)))
        .map_err(|_| err(INVALID))?;
    youtube_results(&data, kind)
}

/// The shared parts of a result row and the top result card.
struct YoutubeItem<'a> {
    title: &'a Value,
    details: &'a Value,
    /// The details of an unfiltered result start with its localized kind.
    labelled: bool,
    video: Option<&'a str>,
    browse: Option<&'a str>,
    /// The playlist behind an album's play button.
    list: Option<&'a str>,
    thumbnail: &'a Value,
}

impl<'a> YoutubeItem<'a> {
    fn row(item: &'a Value, labelled: bool) -> Self {
        let text = "/musicResponsiveListItemFlexColumnRenderer/text/runs";
        let runs = |column: usize| {
            item["flexColumns"][column]
                .pointer(text)
                .unwrap_or(&Value::Null)
        };
        Self {
            title: &runs(0)[0],
            details: runs(1),
            labelled,
            video: item["playlistItemData"]["videoId"].as_str(),
            browse: item["navigationEndpoint"]["browseEndpoint"]["browseId"].as_str(),
            list: item
                .pointer("/overlay/musicItemThumbnailOverlayRenderer/content/musicPlayButtonRenderer/playNavigationEndpoint/watchPlaylistEndpoint/playlistId")
                .and_then(Value::as_str),
            thumbnail: &item["thumbnail"],
        }
    }

    fn card(card: &'a Value) -> Self {
        let title = &card["title"]["runs"][0];
        let endpoint = &title["navigationEndpoint"];
        Self {
            title,
            details: &card["subtitle"]["runs"],
            labelled: true,
            video: endpoint["watchEndpoint"]["videoId"].as_str(),
            browse: endpoint["browseEndpoint"]["browseId"].as_str(),
            list: card["buttons"]
                .as_array()
                .into_iter()
                .flatten()
                .find_map(|button| {
                    button
                        .pointer("/buttonRenderer/command/watchPlaylistEndpoint/playlistId")?
                        .as_str()
                }),
            thumbnail: &card["thumbnail"],
        }
    }

    fn video_type(&self) -> &str {
        self.title
            .pointer("/navigationEndpoint/watchEndpoint/watchEndpointMusicSupportedConfigs/watchEndpointMusicConfig/musicVideoType")
            .and_then(Value::as_str)
            .unwrap_or_default()
    }

    /// Artists, profiles and podcasts are ordinary results without a target of their own.
    fn is_music(&self) -> bool {
        !self.video_type().contains("PODCAST")
            && self
                .browse
                .is_none_or(|id| id.starts_with("VL") || id.starts_with("MPREb_"))
    }

    fn target(&self) -> Option<(Kind, String)> {
        // An ID must not smuggle in further playback parameters.
        let valid = |id: &str| {
            id.bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
        };
        let (kind, path, id) = if let Some(id) = self.video {
            // An audio track is a song. Everything else, uploads included, is a video.
            let song = matches!(self.video_type(), "" | "MUSIC_VIDEO_TYPE_ATV");
            let kind = if song { Kind::Track } else { Kind::Video };
            (kind, "watch?v", id)
        } else if let Some(id) = self.browse?.strip_prefix("VL") {
            (Kind::Playlist, "playlist?list", id)
        } else {
            (Kind::Album, "playlist?list", self.list?)
        };
        let url = format!("https://music.youtube.com/{path}={id}");
        valid(id).then(|| config::youtube_music_uri(&url).ok().map(|url| (kind, url)))?
    }

    fn artist(&self, kind: Kind) -> Option<String> {
        let parts: Vec<_> = self
            .details
            .as_array()?
            .split(|run| run["text"].as_str().is_some_and(|text| text.trim() == "•"))
            .collect();
        let linked = |run: &Value| {
            run.pointer("/navigationEndpoint/browseEndpoint/browseEndpointContextSupportedConfigs/browseEndpointContextMusicConfig/pageType")
                .and_then(Value::as_str)
                .is_some_and(|page| page.ends_with("_ARTIST") || page.ends_with("_USER_CHANNEL"))
        };
        // Some artists have no page. They follow the kind, which albums always name.
        let position = usize::from(self.labelled || kind == Kind::Album);
        let part = parts
            .iter()
            .find(|runs| runs.iter().any(linked))
            .or_else(|| parts.get(position))?;
        Some(part.iter().filter_map(|run| run["text"].as_str()).collect())
    }

    fn result(&self, requested: Kind) -> Option<Track> {
        let (kind, url) = self.target()?;
        let single = |kind| matches!(kind, Kind::Track | Kind::Video);
        let kind = match requested {
            Kind::All => kind,
            // The song and video filters decide for themselves what belongs to them.
            _ if requested == kind || single(requested) && single(kind) => requested,
            _ => return None,
        };
        track(
            kind,
            self.title["text"].as_str()?,
            self.artist(kind).unwrap_or_default(),
            url,
            thumbnail(&self.thumbnail["musicThumbnailRenderer"]["thumbnail"]["thumbnails"]),
        )
    }
}

fn youtube_results(response: &Value, requested: Kind) -> Result<Vec<Track>> {
    let sections = response.pointer("/contents/tabbedSearchResultsRenderer/tabs/0/tabRenderer/content/sectionListRenderer/contents")
        .and_then(Value::as_array).ok_or_else(|| err(INVALID))?;
    let mut items = Vec::new();
    let mut empty = false;
    for section in sections {
        empty |= section.get("messageRenderer").is_some()
            || section.get("musicNoResultsRenderer").is_some();
        // The best match, sometimes with related songs and videos below it.
        let card = &section["musicCardShelfRenderer"];
        if card.is_object() {
            items.push(YoutubeItem::card(card));
        }
        // Filtered results share one shelf. Unfiltered ones have a section each.
        let mixed = &section["itemSectionRenderer"];
        for group in [card, mixed, &section["musicShelfRenderer"]] {
            for row in group["contents"].as_array().into_iter().flatten() {
                empty |= row.get("messageRenderer").is_some();
                if let Some(item) = row.get("musicResponsiveListItemRenderer") {
                    items.push(YoutubeItem::row(item, mixed.is_object()));
                }
            }
        }
    }
    if items.is_empty() && !empty {
        return Err(err(INVALID));
    }
    collect(items.iter().filter(|item| item.is_music()), |item| {
        item.result(requested)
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
        let items = spotify_results(&json!({"tracks":[bad,good,good]}), Kind::Track).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].artist, "One, Two");
        assert_eq!(
            items[0].url,
            "https://open.spotify.com/track/1234567890123456789012"
        );
        let mut web = good.clone();
        web["artists"] = json!([{"name":"One"},{"name":"Two"}]);
        let items = spotify_results(&json!({"tracks":{"items":[web]}}), Kind::Track).unwrap();
        assert_eq!(items[0].artist, "One, Two");
        assert!(spotify_results(&json!({"tracks":[]}), Kind::Track)
            .unwrap()
            .is_empty());
        assert!(spotify_results(&json!({"tracks":[bad]}), Kind::Track).is_err());
        assert!(spotify_results(&json!({}), Kind::Track).is_err());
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

    fn run(text: &str, page: &str) -> Value {
        json!({"text":text,"navigationEndpoint":{"browseEndpoint":{"browseEndpointContextSupportedConfigs":
            {"browseEndpointContextMusicConfig":{"pageType":page}}}}})
    }
    fn watch(title: &str, id: &str, kind: &str) -> Value {
        json!({"text":title,"navigationEndpoint":{"watchEndpoint":{"videoId":id,"watchEndpointMusicSupportedConfigs":
            {"watchEndpointMusicConfig":{"musicVideoType":format!("MUSIC_VIDEO_TYPE_{kind}")}}}}})
    }
    fn sections(sections: Value) -> Value {
        json!({"contents":{"tabbedSearchResultsRenderer":{"tabs":[{"tabRenderer":{"content":
            {"sectionListRenderer":{"contents":sections}}}}]}}})
    }

    #[test]
    fn youtube_mixes_kinds_in_its_own_order_after_the_top_result() {
        let row = |title: Value, details: Value, extra: Value| {
            let mut item = json!({"flexColumns":[
                {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[title]}}},
                {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":details}}}
            ]});
            for (key, value) in extra.as_object().unwrap() {
                item[key] = value.clone();
            }
            json!({"itemSectionRenderer":{"contents":[{"musicResponsiveListItemRenderer":item}]}})
        };
        let single = |id: &str, kind: &str, details: Value| {
            row(
                watch(id, id, kind),
                details,
                json!({"playlistItemData":{"videoId":id}}),
            )
        };
        let page = |id: &str, list: &str, details: Value| {
            row(
                json!({"text":id}),
                details,
                json!({"navigationEndpoint":{"browseEndpoint":{"browseId":id}},
                    "overlay":{"musicItemThumbnailOverlayRenderer":{"content":{"musicPlayButtonRenderer":
                        {"playNavigationEndpoint":{"watchPlaylistEndpoint":{"playlistId":list}}}}}}}),
            )
        };
        let dot = json!({"text":" • "});
        let channel = run("Lattice", "MUSIC_PAGE_TYPE_USER_CHANNEL");
        let response = sections(json!([
            {"musicCardShelfRenderer":{
                "title":{"runs":[watch("Spider Dance (Piano)", "MiTek_adqkc", "UGC")]},
                "subtitle":{"runs":[{"text":"Video"},dot,channel,dot,{"text":"2:02"}]},
                "contents":[{"messageRenderer":{}},{"musicResponsiveListItemRenderer":{
                    "playlistItemData":{"videoId":"cardrow1234"},
                    "flexColumns":[
                        {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[watch("Official", "cardrow1234", "OMV")]}}},
                        {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"No page"},dot,{"text":"10 views"}]}}}
                    ]}}]
            }},
            single("song1234567", "ATV", json!([{"text":"Şarkı"},dot,{"text":"No page"}])),
            single("MiTek_adqkc", "UGC", json!([{"text":"Video"},dot,channel])),
            single("podcast1234", "PODCAST_EPISODE", json!([{"text":"Bölüm"}])),
            page("UCartist", "", json!([{"text":"Sanatçı"}])),
            page("MPSPpodcast", "PLpodcast", json!([{"text":"Podcast"}])),
            page("MPREb_album", "OLAK5uy_a-1", json!([{"text":"Albüm"},dot,run("A", "MUSIC_PAGE_TYPE_ARTIST"),
                {"text":" ve "},run("B", "MUSIC_PAGE_TYPE_ARTIST"),dot,{"text":"2019"}])),
            page("MPREb_other", "OLAK&index=2", json!([{"text":"Albüm"}])),
            page("VLPL_1", "PL_1", json!([{"text":"Oynatma listesi"},dot,{"text":"YouTube Music"},dot,{"text":"85 şarkı"}])),
        ]));
        let results = youtube_results(&response, Kind::All).unwrap();
        let found: Vec<_> = results
            .iter()
            .map(|t| {
                let target = t.url.trim_start_matches("https://music.youtube.com/");
                (t.kind, t.artist.as_str(), target)
            })
            .collect();
        assert_eq!(
            found,
            [
                (Kind::Video, "Lattice", "watch?v=MiTek_adqkc"),
                (Kind::Video, "No page", "watch?v=cardrow1234"),
                (Kind::Track, "No page", "watch?v=song1234567"),
                (Kind::Album, "A ve B", "playlist?list=OLAK5uy_a-1"),
                (Kind::Playlist, "YouTube Music", "playlist?list=PL_1"),
            ]
        );
        assert_eq!(serde_json::to_value(&results[0]).unwrap()["kind"], "video");
    }

    #[test]
    fn youtube_tells_no_results_from_an_unknown_answer() {
        let message = json!({"messageRenderer":{}});
        let profile = json!({"musicResponsiveListItemRenderer":
            {"navigationEndpoint":{"browseEndpoint":{"browseId":"UCprofile"}}}});
        for contents in [
            json!([message]),
            json!([{"itemSectionRenderer":{"contents":[message]}}]),
            json!([{"itemSectionRenderer":{"contents":[profile]}}]),
        ] {
            assert!(youtube_results(&sections(contents), Kind::All)
                .unwrap()
                .is_empty());
        }
        let unknown = json!({"musicResponsiveListItemRenderer":{}});
        for contents in [
            json!([]),
            json!([{"newRenderer":{}}]),
            json!([{"itemSectionRenderer":{"contents":[unknown]}}]),
        ] {
            assert!(youtube_results(&sections(contents), Kind::All).is_err());
        }
    }

    #[test]
    fn spotify_mixes_kinds_by_its_best_groups_and_keeps_every_kind() {
        let items = |kind: &str, count: usize| -> Vec<Value> {
            (0..count)
                .map(|i| json!({"uri":format!("spotify:{kind}:{i:022}"),"name":"N","artists":["A"],"author":"O"}))
                .collect()
        };
        let mut response = json!({"artists":[{}],"tracks":items("track", 12),"albums":items("album", 2),
            "playlists":items("playlist", 8),"categories_order":["albums","artists"]});
        let kinds = |response: &Value| {
            spotify_results(response, Kind::All)
                .unwrap()
                .iter()
                .map(|t| t.kind)
                .collect::<Vec<_>>()
        };
        let expected = [
            vec![Kind::Album; 2],
            vec![Kind::Track; 5],
            vec![Kind::Playlist; 5],
        ]
        .concat();
        assert_eq!(kinds(&response), expected);
        let albums = spotify_results(&response, Kind::Album).unwrap();
        assert_eq!(albums.len(), 2);
        assert_eq!(albums[0].artist, "A");
        assert_eq!(
            albums[1].url,
            "https://open.spotify.com/album/0000000000000000000001"
        );
        // The Web API names no order.
        response["categories_order"].take();
        response["tracks"] = json!({"items":items("track", 1)});
        response["playlists"] = json!({"items":[]});
        assert_eq!(kinds(&response), [Kind::Track, Kind::Album, Kind::Album]);
        // Spotify has no video results; asking for them needs no request.
        assert!(
            search(&Settings::default(), Source::Spotify, Kind::Video, "song")
                .unwrap()
                .is_empty()
        );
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
            Kind::Track,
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
        for (kind, query) in [
            (Kind::All, "Oasis Wonderwall"),
            (Kind::Track, "Oasis Wonderwall"),
            (Kind::Video, "Oasis Wonderwall"),
            (Kind::Album, "Abbey Road"),
            (Kind::Playlist, "rock"),
        ] {
            let tracks = search(settings, source, kind, query).unwrap();
            if source == Source::Spotify && kind == Kind::Video {
                assert!(tracks.is_empty());
                continue;
            }
            assert!(!tracks.is_empty() && tracks.len() <= LIMIT);
            for track in &tracks {
                println!("{:?} | {} | {}", track.kind, track.title, track.artist);
                assert!(config::target_for_settings(&track.url, settings));
                assert!(!track.artist.is_empty());
                assert!(kind == Kind::All || track.kind == kind);
            }
            assert!(tracks
                .iter()
                .filter_map(|t| t.cover.as_deref())
                .take(2)
                .any(|url| artwork::search_cover(url)
                    .is_some_and(|image| image.starts_with("data:image/"))));
            let finds = |title: &str, artist: &str| {
                tracks.iter().any(|t| {
                    t.title.to_lowercase().contains(title)
                        && t.artist.to_lowercase().contains(artist)
                })
            };
            match kind {
                Kind::Album => assert!(finds("abbey road", "beatles")),
                Kind::Playlist => (),
                _ => assert!(finds("wonderwall", "oasis")),
            }
            if kind == Kind::All {
                assert!(tracks.iter().any(|t| t.kind != tracks[0].kind));
            }
        }
        if source == Source::YoutubeMusic {
            let tracks = search(settings, source, Kind::All, "lattice spider dance").unwrap();
            assert!(tracks
                .iter()
                .any(|t| t.kind == Kind::Video && t.artist == "Lattice"));
        }
    }
}
