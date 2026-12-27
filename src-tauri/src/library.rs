//! Music the user picked before: recent choices and favourites.
//! Kept in one file on this computer, apart from settings and without covers.
use crate::{config, model::*};
use serde::{Deserialize, Serialize};
use std::{
    path::{Path, PathBuf},
    sync::Mutex,
};

const RECENTS: usize = 12;
const FAVORITES: usize = 100;

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase", default)]
pub struct Items {
    /// Newest first.
    pub recents: Vec<MusicItem>,
    pub favorites: Vec<MusicItem>,
}

pub struct Library {
    path: PathBuf,
    items: Mutex<Items>,
}

fn youtube(item: &MusicItem) -> bool {
    item.url.starts_with("https://music.youtube.com/")
}

impl Library {
    pub fn load(directory: &Path) -> Self {
        let path = directory.join("music-library.json");
        let items = match std::fs::read(&path) {
            Ok(bytes) => serde_json::from_slice(&bytes).unwrap_or_else(|_| {
                // Start empty, but never overwrite a file that could not be read.
                let _ = std::fs::rename(&path, path.with_extension("broken.json"));
                Items::default()
            }),
            Err(_) => Items::default(),
        };
        Self {
            path,
            items: Mutex::new(items),
        }
    }
    /// The items the committed player can start.
    pub fn visible(&self, settings: &Settings) -> Items {
        let mut items = self.items.lock().map(|i| i.clone()).unwrap_or_default();
        for list in [&mut items.recents, &mut items.favorites] {
            list.retain(|item| config::target_for_settings(&item.url, settings));
        }
        items
    }
    fn change(&self, change: impl FnOnce(&mut Items) -> Result<()>) -> Result<()> {
        let mut items = self
            .items
            .lock()
            .map_err(|_| err("Müzik listesi kaydedilemedi."))?;
        let mut next = items.clone();
        change(&mut next)?;
        if next != *items {
            config::atomic_write(&self.path, &serde_json::to_vec_pretty(&next)?)?;
            *items = next;
        }
        Ok(())
    }
    pub fn played(&self, item: MusicItem) -> Result<()> {
        self.change(|items| {
            items.recents.retain(|other| other.url != item.url);
            items.recents.insert(0, item);
            // One service must not push out the other's history.
            let mut kept = [0; 2];
            items.recents.retain(|item| {
                let count = &mut kept[usize::from(youtube(item))];
                *count += 1;
                *count <= RECENTS
            });
            Ok(())
        })
    }
    pub fn favorite(&self, item: MusicItem, on: bool) -> Result<()> {
        self.change(|items| {
            let known = items.favorites.iter().any(|other| other.url == item.url);
            if on && !known {
                if items.favorites.len() >= FAVORITES {
                    return Err(err("Favori listesi dolu. Önce birini çıkar."));
                }
                items.favorites.insert(0, item);
            } else if !on {
                items.favorites.retain(|other| other.url != item.url);
            }
            Ok(())
        })
    }
    pub fn clear_recents(&self) -> Result<()> {
        self.change(|items| {
            items.recents.clear();
            Ok(())
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::search::Kind;

    fn song(index: usize) -> MusicItem {
        item(&format!("spotify:track:{index:022}"))
    }
    fn item(url: &str) -> MusicItem {
        MusicItem {
            kind: Kind::Track,
            title: "Song".into(),
            artist: "Artist".into(),
            url: url.into(),
        }
    }
    fn spotify() -> Settings {
        Settings::default()
    }
    fn youtube_music() -> Settings {
        Settings {
            provider: Provider::System,
            target_player: "browser:music.youtube.com".into(),
            ..Settings::default()
        }
    }

    #[test]
    fn recents_are_unique_newest_first_and_bounded_per_service() {
        let directory = tempfile::tempdir().unwrap();
        let library = Library::load(directory.path());
        let video = item("https://music.youtube.com/watch?v=LkoXilp7FPY");
        library.played(video.clone()).unwrap();
        for index in 0..20 {
            library.played(song(index)).unwrap();
        }
        library.played(song(15)).unwrap();
        let recents = library.visible(&spotify()).recents;
        assert_eq!(recents.len(), RECENTS);
        assert_eq!(recents[..3], [song(15), song(19), song(18)]);
        assert_eq!(library.visible(&youtube_music()).recents, [video]);

        // The same lists return after a restart; clearing keeps favourites.
        library.favorite(song(1), true).unwrap();
        library.favorite(song(1), true).unwrap();
        let library = Library::load(directory.path());
        assert_eq!(library.visible(&spotify()).recents, recents);
        library.clear_recents().unwrap();
        let library = Library::load(directory.path());
        assert!(library.visible(&youtube_music()).recents.is_empty());
        assert_eq!(library.visible(&spotify()).favorites, [song(1)]);
        library.favorite(song(1), false).unwrap();
        assert!(library.visible(&spotify()).favorites.is_empty());
    }

    #[test]
    fn an_unreadable_file_is_set_aside_instead_of_overwritten() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("music-library.json");
        std::fs::write(&path, "{ broken").unwrap();
        let library = Library::load(directory.path());
        library.played(song(1)).unwrap();
        assert_eq!(library.visible(&spotify()).recents, [song(1)]);
        assert_eq!(
            std::fs::read_to_string(directory.path().join("music-library.broken.json")).unwrap(),
            "{ broken"
        );
    }
}
