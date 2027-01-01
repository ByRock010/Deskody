//! Covers of the music rules play, kept on this computer for the main window.
//! Apart from settings and exported rules; a cover goes when no rule uses it any more.
use crate::{artwork, config, model::*};
use base64::{engine::general_purpose::STANDARD, Engine};
use sha2::{Digest, Sha256};
use std::{
    collections::HashSet,
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
};

const MAX_BYTES: usize = 256 * 1024;

#[derive(Clone)]
pub struct Covers {
    directory: PathBuf,
    /// Saved covers, and those that could not be saved since the start.
    settled: Arc<Mutex<HashSet<String>>>,
}

fn name(music: &str) -> String {
    Sha256::digest(music.as_bytes())
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}
fn rule_music(rule: &Rule) -> Option<&str> {
    match &rule.action {
        Action::Play {
            playlist: Some(music),
            ..
        } => Some(music),
        _ => None,
    }
}

impl Covers {
    pub fn load(directory: &Path) -> Self {
        let directory = directory.join("covers");
        let settled = std::fs::read_dir(&directory)
            .into_iter()
            .flatten()
            .flatten()
            .filter_map(|entry| entry.file_name().into_string().ok())
            .collect();
        Self {
            directory,
            settled: Arc::new(Mutex::new(settled)),
        }
    }
    pub fn get(&self, music: &str) -> Option<String> {
        let file = self.directory.join(name(music));
        if std::fs::metadata(&file).ok()?.len() > MAX_BYTES as u64 {
            return None;
        }
        artwork::data_uri(&std::fs::read(file).ok()?)
    }
    /// Takes the data URI the windows show, never an address.
    pub fn put(&self, music: &str, image: &str) -> Result<()> {
        let refused = || err("Kapak kaydedilemedi.");
        config::media_uri(music)?;
        let (_, encoded) = image.split_once(";base64,").ok_or_else(refused)?;
        if encoded.len() > MAX_BYTES / 3 * 4 + 4 {
            return Err(refused());
        }
        let bytes = STANDARD.decode(encoded).map_err(|_| refused())?;
        if bytes.len() > MAX_BYTES || artwork::data_uri(&bytes).is_none() {
            return Err(refused());
        }
        config::atomic_write(&self.directory.join(name(music)), &bytes)?;
        if let Ok(mut settled) = self.settled.lock() {
            settled.insert(name(music));
        }
        Ok(())
    }
    /// Learns the cover of a rule's music while exactly that music plays.
    pub fn observe(&self, settings: &Settings, status: &Status) {
        if !status.keep.as_ref().is_some_and(|keep| keep.kept) {
            return;
        }
        let Some(image) = status.player.as_ref().and_then(|p| p.artwork.clone()) else {
            return;
        };
        let Some(music) = settings
            .rules
            .iter()
            .find(|rule| Some(&rule.id) == status.active_rule.as_ref())
            .and_then(rule_music)
        else {
            return;
        };
        // Marked first, so an unusable image is not tried again with every status.
        if !self
            .settled
            .lock()
            .is_ok_and(|mut settled| settled.insert(name(music)))
        {
            return;
        }
        let (covers, music) = (self.clone(), music.to_owned());
        std::thread::spawn(move || {
            let _ = covers.put(&music, &image);
        });
    }
    pub fn prune(&self, rules: &[Rule]) {
        let used: HashSet<String> = rules.iter().filter_map(rule_music).map(name).collect();
        let Ok(mut settled) = self.settled.lock() else {
            return;
        };
        settled.retain(|file| {
            let keep = used.contains(file);
            // Only names this module gives; anything else in the folder is not ours.
            if !keep && file.len() == 64 && file.bytes().all(|b| b.is_ascii_hexdigit()) {
                let _ = std::fs::remove_file(self.directory.join(file));
            }
            keep
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const SONG: &str = "https://music.youtube.com/watch?v=abcdefghijk";
    const OTHER: &str = "https://music.youtube.com/watch?v=ZYXWVUTSRQP";

    fn png(size: usize) -> String {
        let mut bytes = b"\x89PNG\r\n\x1a\n".to_vec();
        bytes.resize(size, 0);
        format!("data:image/png;base64,{}", STANDARD.encode(bytes))
    }
    fn rule(music: &str) -> Rule {
        Rule {
            id: "rule".into(),
            name: "Rule".into(),
            enabled: true,
            priority: 50,
            matcher: Matcher::App("Code".into()),
            action: Action::Play {
                playlist: Some(music.into()),
                track_label: None,
            },
        }
    }

    #[test]
    fn a_cover_survives_a_restart_and_goes_with_its_rule() {
        let directory = tempfile::tempdir().unwrap();
        Covers::load(directory.path()).put(SONG, &png(900)).unwrap();
        let covers = Covers::load(directory.path());
        assert_eq!(covers.get(SONG), Some(png(900)));
        assert_eq!(covers.get(OTHER), None);
        let foreign = directory.path().join("covers/notes.txt");
        std::fs::write(&foreign, "mine").unwrap();
        let covers = Covers::load(directory.path());
        covers.prune(&[rule(SONG)]);
        assert!(covers.get(SONG).is_some());
        covers.prune(&[rule(OTHER)]);
        assert_eq!(covers.get(SONG), None);
        assert!(foreign.exists());
    }
    #[test]
    fn only_small_images_for_real_music_are_kept() {
        let directory = tempfile::tempdir().unwrap();
        let covers = Covers::load(directory.path());
        for (music, image) in [
            (SONG, png(MAX_BYTES + 1)),
            (SONG, "https://example.com/cover.png".into()),
            (
                SONG,
                format!(
                    "data:image/png;base64,{}",
                    STANDARD.encode("<svg onload=alert(1)>")
                ),
            ),
            ("../../settings.json", png(900)),
        ] {
            assert!(covers.put(music, &image).is_err(), "{music}");
        }
        assert!(!directory.path().join("covers").exists());
    }
    #[test]
    fn another_song_never_becomes_the_cover_of_a_rule() {
        let directory = tempfile::tempdir().unwrap();
        let covers = Covers::load(directory.path());
        let settings = Settings {
            rules: vec![rule(SONG)],
            ..Settings::default()
        };
        let status = |kept: bool| Status {
            active_rule: Some("rule".into()),
            player: Some(Player {
                artwork: Some(png(900)),
                ..Player::default()
            }),
            keep: Some(Keep {
                music: MusicItem {
                    kind: crate::search::Kind::All,
                    title: String::new(),
                    artist: String::new(),
                    url: OTHER.into(),
                },
                kept,
            }),
            ..Status::default()
        };
        covers.observe(&settings, &status(false));
        assert!(covers.settled.lock().unwrap().is_empty());
        covers.observe(&settings, &status(true));
        for _ in 0..200 {
            if covers.get(SONG).is_some() {
                return;
            }
            std::thread::sleep(std::time::Duration::from_millis(10));
        }
        panic!("the cover was not kept");
    }
}
