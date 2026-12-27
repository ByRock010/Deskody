use crate::{engine::Decision, model::*, platform::Platform};
use std::{
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc,
    },
    time::{Duration, Instant},
};

#[derive(Clone, Default, PartialEq, Eq)]
enum WorkRule {
    #[default]
    Unobserved,
    Unmatched,
    Matched(String),
}

struct InterruptedPlayback {
    player_id: String,
    track_id: String,
    confirmed_paused: bool,
}

#[derive(Default)]
pub struct Controller {
    owned: Option<String>,
    paused_by_us: bool,
    expected_playing: bool,
    work_rule: WorkRule,
    manual_pause: Option<WorkRule>,
    /// The work rule during which the user picked their own music.
    chosen_during: Option<WorkRule>,
    interrupted: Option<InterruptedPlayback>,
    /// The play rule in effect, cleared when its context is left.
    applied_rule: Option<String>,
    last_playlist: Option<String>,
    /// First track confirmed after starting `last_playlist`. Providers may
    /// substitute another ID for the requested song.
    started_track: Option<String>,
    last_action: Option<Instant>,
}

impl Controller {
    pub fn transport_requested(&mut self) {
        // Transient buffering during skip/seek is not a manual pause.
        self.last_action = Some(Instant::now());
        self.cancel_interruption_resume();
    }
    pub fn observe(&mut self, player: Option<&Player>) {
        if let (Some(interrupted), Some(player)) = (&mut self.interrupted, player) {
            if interrupted.player_id != player.id
                || interrupted.track_id != player.track_id
                || (interrupted.confirmed_paused && player.playing == Some(true))
            {
                interrupted.track_id.clear();
            } else if player.playing == Some(false) {
                interrupted.confirmed_paused = true;
            }
        }
        if self
            .last_action
            .is_some_and(|t| t.elapsed() < Duration::from_secs(3))
        {
            return;
        }
        if let Some(player) = player {
            if self.owned.as_deref() == Some(&player.id)
                && self.applied_rule.is_some()
                && self.started_track.is_none()
                && player.playing == Some(true)
                && is_music(&player.track_id)
            {
                self.started_track = Some(player.track_id.clone());
            }
            if self.owned.as_deref() == Some(&player.id)
                && self.expected_playing
                && player.playing == Some(false)
                && !self.paused_by_us
            {
                self.pause_manually();
            }
        }
    }
    pub fn pause_manually(&mut self) {
        self.manual_pause = Some(self.work_rule.clone());
        self.expected_playing = false;
        self.cancel_interruption_resume();
    }
    /// The user started something specific. The work rule in effect keeps it instead of
    /// its own music; a different rule or an explicit return to automation ends that.
    pub fn choose_music(&mut self, player_id: &str) {
        self.owned = Some(player_id.to_owned());
        self.chosen_during = Some(self.work_rule.clone());
        // Never record the chosen track as the one this rule started.
        self.started_track.get_or_insert_with(String::new);
        self.continue_interrupted_playback();
    }
    pub fn has_chosen_music(&self) -> bool {
        self.chosen_during.is_some()
    }
    /// The rule started this music itself and nothing visibly replaced it.
    pub fn follows(&self, rule_id: &str, uri: &str, player: &Player) -> bool {
        self.chosen_during.is_none()
            && self.applied_rule.as_deref() == Some(rule_id)
            && self.last_playlist.as_deref() == Some(uri)
            && !self.song_was_replaced(uri, player)
    }
    /// The current music just became this rule's own: it continues instead of starting over.
    pub fn keep(&mut self, player: &Player, rule_id: &str, uri: &str) {
        self.work_rule = WorkRule::Matched(rule_id.to_owned());
        self.applied_rule = Some(rule_id.to_owned());
        self.last_playlist = Some(uri.to_owned());
        self.started_track = Some(player.track_id.clone());
        self.owned = Some(player.id.clone());
        self.chosen_during = None;
        if player.playing == Some(true) {
            self.manual_pause = None;
            self.paused_by_us = false;
            self.expected_playing = true;
        } else if self.interrupted.is_none() {
            // Saving a rule must not start music the user left paused.
            self.manual_pause = Some(self.work_rule.clone());
            self.expected_playing = false;
        }
    }
    /// The rule from `keep` is gone. Its music stays as the user's own choice.
    pub fn undo_keep(&mut self, player_id: &str) {
        self.work_rule = WorkRule::Unobserved;
        self.applied_rule = None;
        self.last_playlist = None;
        self.owned = Some(player_id.to_owned());
        self.chosen_during = Some(WorkRule::Unobserved);
        if let Some(rule) = &mut self.manual_pause {
            *rule = WorkRule::Unobserved;
        }
    }
    pub fn has_interrupted_playback(&self) -> bool {
        self.interrupted.is_some()
    }
    pub fn continue_interrupted_playback(&mut self) {
        self.interrupted = None;
        self.manual_pause = None;
        self.paused_by_us = false;
        self.expected_playing = true;
        self.last_action = Some(Instant::now());
    }
    pub fn player_changed(&mut self) {
        self.cancel_interruption_resume();
        *self = Self {
            interrupted: self.interrupted.take(),
            applied_rule: self.applied_rule.take(),
            ..Self::default()
        };
    }
    fn cancel_interruption_resume(&mut self) {
        if let Some(interrupted) = &mut self.interrupted {
            interrupted.track_id.clear();
        }
    }
    pub fn is_manually_paused(&self) -> bool {
        self.manual_pause.is_some()
    }
    pub fn observe_work_rule(&mut self, decision: &Decision, stable: bool) -> bool {
        // Media interruptions are temporary and do not replace the work rule.
        if decision.is_media_interrupt() {
            return false;
        }
        match (&self.work_rule, decision.rule_id()) {
            (WorkRule::Matched(previous), Some(id)) if previous == id => {}
            (_, Some(id)) => self.work_rule = WorkRule::Matched(id.to_owned()),
            (_, None) => self.work_rule = WorkRule::Unmatched,
        }
        match &mut self.chosen_during {
            Some(rule @ WorkRule::Unobserved) => *rule = self.work_rule.clone(),
            Some(rule) if stable && *rule != self.work_rule => self.chosen_during = None,
            _ => {}
        }
        match &mut self.manual_pause {
            Some(rule @ WorkRule::Unobserved) => *rule = self.work_rule.clone(),
            Some(rule) if stable && *rule != self.work_rule => {
                self.manual_pause = None;
                return true;
            }
            _ => {}
        }
        false
    }
    pub fn reset_rule_playback(&mut self) {
        *self = Self {
            work_rule: std::mem::take(&mut self.work_rule),
            manual_pause: self.manual_pause.take(),
            interrupted: self.interrupted.take(),
            ..Self::default()
        };
    }
    pub fn relinquish(&mut self) {
        *self = Self::default();
    }
    pub fn leave_context(&mut self) {
        // Do not reinterpret a pause outside the rule as a fresh manual override.
        self.expected_playing = false;
        self.applied_rule = None;
    }
    /// The context reached a play rule that was not in effect before.
    fn enters_rule(&self, decision: &Decision) -> bool {
        matches!(self.work_rule, WorkRule::Matched(_))
            && matches!(decision, Decision::Play { rule_id, .. }
                if self.applied_rule.as_ref() != Some(rule_id))
    }
    /// A rule for one song whose player has since moved to something else.
    fn song_was_replaced(&self, uri: &str, player: &Player) -> bool {
        is_single_song(uri)
            && is_music(&player.track_id)
            && !uri.ends_with(&player.track_id)
            && self.started_track.as_ref() != Some(&player.track_id)
    }
    pub fn apply(
        &mut self,
        adapter: &mut dyn Platform,
        player: &Player,
        decision: &Decision,
        fade_ms: u64,
        cancel: &Arc<AtomicU64>,
        generation: u64,
    ) -> Result<()> {
        let enters_rule = self.enters_rule(decision);
        if enters_rule {
            // Returning to the interrupted track only applies to the same rule.
            // A new rule must start its own music, even if the player was paused.
            self.interrupted = None;
        }
        if !matches!(decision, Decision::Pause { .. }) {
            if let Some(interrupted) = &self.interrupted {
                if !self.is_manually_paused()
                    && interrupted.confirmed_paused
                    && interrupted.player_id == player.id
                    && !interrupted.track_id.is_empty()
                    && interrupted.track_id == player.track_id
                    && player.playing == Some(false)
                    && player.can_play
                {
                    transition(adapter, player, None, false, fade_ms, cancel, generation)?;
                    self.expected_playing = true;
                    self.paused_by_us = false;
                    self.last_action = Some(Instant::now());
                }
                self.interrupted = None;
                return Ok(());
            }
        }
        match decision {
            Decision::Hold => {
                self.leave_context();
                Ok(())
            }
            Decision::Pause { .. } => {
                if !decision.is_media_interrupt() {
                    self.interrupted = None;
                    self.applied_rule = None;
                }
                let was_playing = player.playing == Some(true);
                if was_playing {
                    if !player.can_pause {
                        return Err(err("Oynatıcı duraklatmayı desteklemiyor"));
                    }
                    transition(adapter, player, None, true, fade_ms, cancel, generation)?;
                    self.owned = Some(player.id.clone());
                    self.paused_by_us = true;
                    self.expected_playing = false;
                    self.last_action = Some(Instant::now());
                }
                if decision.is_media_interrupt() && self.interrupted.is_none() {
                    self.interrupted = Some(InterruptedPlayback {
                        player_id: player.id.clone(),
                        // An already paused player stays paused after the interruption.
                        track_id: if was_playing {
                            player.track_id.clone()
                        } else {
                            String::new()
                        },
                        confirmed_paused: false,
                    });
                }
                Ok(())
            }
            Decision::Play {
                playlist, rule_id, ..
            } => {
                if self.is_manually_paused() {
                    return Ok(());
                }
                if !player.can_play {
                    return Err(err("Oynatıcı çalmayı desteklemiyor"));
                }
                let canonical = playlist
                    .as_ref()
                    .map(|u| crate::config::media_uri(u))
                    .transpose()?;
                let keeps_choice = self.chosen_during.as_ref() == Some(&self.work_rule);
                let change_playlist = !keeps_choice
                    && canonical.as_ref().is_some_and(|uri| {
                        self.last_playlist != canonical
                            || self.owned.as_deref() != Some(&player.id)
                            || (enters_rule && self.song_was_replaced(uri, player))
                    });
                if change_playlist {
                    require_open(player)?;
                }
                if player.playing == Some(true) && !change_playlist {
                    self.owned = Some(player.id.clone());
                    self.expected_playing = true;
                    self.paused_by_us = false;
                    self.applied_rule = Some(rule_id.clone());
                    return Ok(());
                }
                transition(
                    adapter,
                    player,
                    if change_playlist {
                        canonical.as_deref()
                    } else {
                        None
                    },
                    false,
                    fade_ms,
                    cancel,
                    generation,
                )?;
                self.owned = Some(player.id.clone());
                if change_playlist {
                    self.started_track = None;
                }
                if !keeps_choice {
                    self.last_playlist = canonical;
                }
                self.applied_rule = Some(rule_id.clone());
                self.paused_by_us = false;
                self.expected_playing = true;
                self.last_action = Some(Instant::now());
                Ok(())
            }
        }
    }
}

pub fn require_open(player: &Player) -> Result<()> {
    if player.can_open_uri {
        return Ok(());
    }
    Err(err(if player.id == "browser:music.youtube.com" {
        "Liste başlatmak için Deskody Bridge eklentisini güncelleyip YouTube Music sayfasını yenileyin"
    } else {
        "Bu oynatıcı liste açmayı desteklemiyor; mevcut müzik kuralını kullanın"
    }))
}

fn is_music(track_id: &str) -> bool {
    !track_id.is_empty() && !track_id.starts_with("spotify:ad:")
}

fn is_single_song(uri: &str) -> bool {
    uri.starts_with("spotify:track:") || (uri.contains("watch?v=") && !uri.contains("list="))
}

fn cancelled(cancel: &AtomicU64, generation: u64) -> Result<()> {
    if cancel.load(Ordering::Relaxed) != generation {
        Err(err("İşlem yeni kullanıcı isteği nedeniyle iptal edildi"))
    } else {
        Ok(())
    }
}

fn fade(
    adapter: &mut dyn Platform,
    id: &str,
    from: f64,
    to: f64,
    duration: u64,
    cancel: &AtomicU64,
    generation: u64,
) -> Result<()> {
    let max_steps = if id.starts_with("spotify:web:") || id.starts_with("browser:") {
        3
    } else {
        10
    };
    let steps = (duration / 100).clamp(1, max_steps);
    let start = Instant::now();
    for step in 1..=steps {
        cancelled(cancel, generation)?;
        adapter.volume(id, from + (to - from) * step as f64 / steps as f64)?;
        let target = Duration::from_millis(duration * step / steps);
        if let Some(wait) = target.checked_sub(start.elapsed()) {
            std::thread::sleep(wait);
        }
    }
    Ok(())
}

fn transition(
    adapter: &mut dyn Platform,
    player: &Player,
    uri: Option<&str>,
    pause: bool,
    fade_ms: u64,
    cancel: &AtomicU64,
    generation: u64,
) -> Result<()> {
    cancelled(cancel, generation)?;
    if let Some(result) = adapter.transition(player, uri, pause, fade_ms) {
        return result;
    }
    let original = player
        .volume
        .filter(|v| v.is_finite() && (0.0..=1.0).contains(v));
    if fade_ms == 0 || original.is_none() {
        return if pause {
            adapter.pause(&player.id)
        } else {
            adapter.play(&player.id, uri)
        };
    }
    let original = original.unwrap_or(0.5);
    let result = (|| {
        if player.playing == Some(true) {
            fade(
                adapter,
                &player.id,
                original,
                0.0,
                fade_ms / 2,
                cancel,
                generation,
            )?;
        } else {
            adapter.volume(&player.id, 0.0)?;
        }
        cancelled(cancel, generation)?;
        if pause {
            adapter.pause(&player.id)?;
        } else {
            adapter.play(&player.id, uri)?;
            fade(
                adapter,
                &player.id,
                0.0,
                original,
                fade_ms / 2,
                cancel,
                generation,
            )?;
        }
        Ok(())
    })();
    // Restore even on cancellation or player failure; never leave a player accidentally muted.
    let restore = adapter.volume(&player.id, original);
    if result.is_err() && pause && cancel.load(Ordering::Relaxed) == generation {
        // Volume support may disappear mid-fade. The interrupt must still pause playback.
        adapter.pause(&player.id)?;
        return restore;
    }
    result.and(restore)
}

#[cfg(test)]
mod tests {
    use super::*;
    struct Fake {
        calls: Vec<String>,
        fail_play: bool,
    }
    impl Platform for Fake {
        fn context(&mut self, _: &Settings) -> Result<Context> {
            unreachable!()
        }
        fn permissions(&self) -> Permissions {
            unreachable!()
        }
        fn request_permission(&self, _: &str) -> Result<()> {
            unreachable!()
        }
        fn players(&mut self, _: &Settings) -> Result<Vec<Player>> {
            unreachable!()
        }
        fn play(&mut self, _: &str, _: Option<&str>) -> Result<()> {
            self.calls.push("play".into());
            if self.fail_play {
                Err(err("failed"))
            } else {
                Ok(())
            }
        }
        fn pause(&mut self, _: &str) -> Result<()> {
            self.calls.push("pause".into());
            Ok(())
        }
        fn volume(&mut self, _: &str, v: f64) -> Result<()> {
            self.calls.push(format!("v:{v:.2}"));
            Ok(())
        }
        fn transition(
            &mut self,
            player: &Player,
            uri: Option<&str>,
            pause: bool,
            fade_ms: u64,
        ) -> Option<Result<()>> {
            if player.id != "browser:music.youtube.com" {
                return None;
            }
            self.calls.push(format!(
                "transition:{pause}:{fade_ms}:{}",
                uri.unwrap_or("")
            ));
            Some(if self.fail_play {
                Err(err("remote error"))
            } else {
                Ok(())
            })
        }
        fn media_key(&mut self) -> Result<()> {
            unreachable!()
        }
    }
    #[test]
    fn remote_transition_owns_volume_and_cleanup_on_success_and_failure() {
        for fail_play in [false, true] {
            let mut fake = Fake {
                calls: vec![],
                fail_play,
            };
            let player = Player {
                id: "browser:music.youtube.com".into(),
                playing: Some(true),
                volume: Some(0.7),
                ..Player::default()
            };
            let uri = "https://music.youtube.com/watch?v=LkoXilp7FPY";
            let result = transition(
                &mut fake,
                &player,
                Some(uri),
                false,
                600,
                &AtomicU64::new(0),
                0,
            );
            assert_eq!(result.is_err(), fail_play);
            // No separate volume/play/pause calls may race the browser's local transaction.
            assert_eq!(fake.calls, [format!("transition:false:600:{uri}")]);
        }
    }
    #[test]
    fn restores_original_volume_on_play_error() {
        let mut f = Fake {
            calls: vec![],
            fail_play: true,
        };
        let p = Player {
            id: "spotify".into(),
            playing: Some(false),
            volume: Some(0.7),
            ..Player::default()
        };
        assert!(transition(&mut f, &p, None, false, 2, &AtomicU64::new(0), 0).is_err());
        assert_eq!(f.calls.last().unwrap(), "v:0.70");
    }
    #[test]
    fn never_toggle_unknown_state_to_pause() {
        let mut f = Fake {
            calls: vec![],
            fail_play: false,
        };
        let mut c = Controller::default();
        let p = Player::default();
        c.apply(
            &mut f,
            &p,
            &crate::engine::Decision::Pause {
                reason: "video".into(),
                rule_id: None,
            },
            0,
            &Arc::new(AtomicU64::new(0)),
            0,
        )
        .unwrap();
        assert!(f.calls.is_empty());
    }
    #[test]
    fn cancelled_transition_has_no_side_effects() {
        let mut f = Fake {
            calls: vec![],
            fail_play: false,
        };
        assert!(transition(
            &mut f,
            &Player::default(),
            None,
            false,
            0,
            &AtomicU64::new(2),
            1
        )
        .is_err());
        assert!(f.calls.is_empty());
    }
    #[test]
    fn manual_pause_is_respected_until_context_changes() {
        let mut f = Fake {
            calls: vec![],
            fail_play: false,
        };
        let mut c = Controller::default();
        let mut p = Player {
            id: "spotify".into(),
            playing: Some(true),
            can_play: true,
            can_pause: true,
            ..Player::default()
        };
        let decision = crate::engine::Decision::Play {
            rule_id: "code".into(),
            name: "Code".into(),
            playlist: None,
        };
        let cancel = Arc::new(AtomicU64::new(0));
        c.observe_work_rule(&decision, true);
        c.apply(&mut f, &p, &decision, 0, &cancel, 0).unwrap();
        p.playing = Some(false);
        c.observe(Some(&p));
        assert!(c.is_manually_paused());
        c.apply(&mut f, &p, &decision, 0, &cancel, 0).unwrap();
        assert!(f.calls.is_empty());
        let other = crate::engine::Decision::Play {
            rule_id: "study".into(),
            name: "Study".into(),
            playlist: None,
        };
        c.observe_work_rule(&other, true);
        c.apply(&mut f, &p, &other, 0, &cancel, 0).unwrap();
        assert_eq!(f.calls, ["play"]);
    }
    #[test]
    fn leaving_and_reentering_the_same_rule_clears_manual_override() {
        let mut f = Fake {
            calls: vec![],
            fail_play: false,
        };
        let mut c = Controller::default();
        let mut p = Player {
            id: "spotify".into(),
            playing: Some(true),
            can_play: true,
            ..Player::default()
        };
        let decision = crate::engine::Decision::Play {
            rule_id: "code".into(),
            name: "Code".into(),
            playlist: None,
        };
        let cancel = Arc::new(AtomicU64::new(0));
        c.observe_work_rule(&decision, true);
        c.apply(&mut f, &p, &decision, 0, &cancel, 0).unwrap();
        p.playing = Some(false);
        c.observe(Some(&p));
        assert!(c.is_manually_paused());
        c.observe_work_rule(&Decision::Hold, true);
        c.leave_context();
        c.observe(Some(&p));
        c.observe_work_rule(&decision, true);
        c.apply(&mut f, &p, &decision, 0, &cancel, 0).unwrap();
        assert_eq!(f.calls, ["play"]);
    }

    #[test]
    fn manual_pause_survives_transient_contexts_and_media_interruptions() {
        let mut controller = Controller::default();
        let work = Decision::Play {
            rule_id: "code".into(),
            name: "Code".into(),
            playlist: None,
        };
        controller.pause_manually();
        controller.observe_work_rule(&work, false);
        controller.observe_work_rule(&Decision::Hold, false);
        controller.observe_work_rule(
            &Decision::Pause {
                reason: "Video".into(),
                rule_id: None,
            },
            true,
        );
        controller.reset_rule_playback();
        controller.observe_work_rule(&work, true);
        assert!(controller.is_manually_paused());

        controller.observe_work_rule(
            &Decision::Pause {
                reason: "Study".into(),
                rule_id: Some("study".into()),
            },
            true,
        );
        assert!(!controller.is_manually_paused());
    }

    #[test]
    fn interruption_resumes_without_reopening_same_playlist() {
        struct Recording {
            calls: Vec<Option<String>>,
        }
        impl Platform for Recording {
            fn context(&mut self, _: &Settings) -> Result<Context> {
                unreachable!()
            }
            fn permissions(&self) -> Permissions {
                unreachable!()
            }
            fn request_permission(&self, _: &str) -> Result<()> {
                unreachable!()
            }
            fn players(&mut self, _: &Settings) -> Result<Vec<Player>> {
                unreachable!()
            }
            fn play(&mut self, _: &str, uri: Option<&str>) -> Result<()> {
                self.calls.push(uri.map(str::to_owned));
                Ok(())
            }
            fn pause(&mut self, _: &str) -> Result<()> {
                Ok(())
            }
            fn volume(&mut self, _: &str, _: f64) -> Result<()> {
                unreachable!()
            }
            fn media_key(&mut self) -> Result<()> {
                unreachable!()
            }
        }
        let mut f = Recording { calls: vec![] };
        let mut c = Controller::default();
        let mut p = Player {
            id: "spotify".into(),
            playing: Some(false),
            can_play: true,
            can_pause: true,
            can_open_uri: true,
            track_id: "track-a".into(),
            ..Player::default()
        };
        let uri = "spotify:playlist:1234567890123456789012";
        let decision = crate::engine::Decision::Play {
            rule_id: "code".into(),
            name: "Code".into(),
            playlist: Some(uri.into()),
        };
        let cancel = Arc::new(AtomicU64::new(0));
        c.apply(&mut f, &p, &decision, 0, &cancel, 0).unwrap();
        p.playing = Some(true);
        c.apply(
            &mut f,
            &p,
            &crate::engine::Decision::Pause {
                reason: "video".into(),
                rule_id: None,
            },
            0,
            &cancel,
            0,
        )
        .unwrap();
        p.playing = Some(false);
        c.observe(Some(&p));
        c.apply(&mut f, &p, &decision, 0, &cancel, 0).unwrap();
        assert_eq!(f.calls, [Some(uri.into()), None]);
    }

    #[test]
    fn changed_track_prevents_resume_and_playlist_fallback_after_an_interruption() {
        let mut adapter = Fake {
            calls: vec![],
            fail_play: false,
        };
        let mut controller = Controller::default();
        let mut player = Player {
            id: "spotify".into(),
            playing: Some(true),
            can_play: true,
            can_pause: true,
            can_open_uri: true,
            track_id: "track-a".into(),
            ..Player::default()
        };
        let cancel = Arc::new(AtomicU64::new(0));
        controller
            .apply(
                &mut adapter,
                &player,
                &Decision::Pause {
                    reason: "Video".into(),
                    rule_id: None,
                },
                0,
                &cancel,
                0,
            )
            .unwrap();
        player.playing = Some(false);
        controller.observe(Some(&player));
        player.track_id = "track-b".into();
        controller.observe(Some(&player));
        controller
            .apply(
                &mut adapter,
                &player,
                &Decision::Play {
                    rule_id: "code".into(),
                    name: "Code".into(),
                    playlist: Some("spotify:playlist:1234567890123456789012".into()),
                },
                0,
                &cancel,
                0,
            )
            .unwrap();
        assert_eq!(adapter.calls, ["pause"]);
    }

    #[test]
    fn a_track_already_paused_before_the_interruption_stays_paused() {
        let mut adapter = Fake {
            calls: vec![],
            fail_play: false,
        };
        let mut controller = Controller::default();
        let player = Player {
            id: "spotify".into(),
            playing: Some(false),
            can_play: true,
            can_pause: true,
            track_id: "track-a".into(),
            ..Player::default()
        };
        let cancel = Arc::new(AtomicU64::new(0));
        let interrupted = Decision::Pause {
            reason: "Call".into(),
            rule_id: None,
        };
        let work = Decision::Play {
            rule_id: "code".into(),
            name: "Code".into(),
            playlist: None,
        };
        controller
            .apply(&mut adapter, &player, &interrupted, 0, &cancel, 0)
            .unwrap();
        controller.observe(Some(&player));
        controller
            .apply(&mut adapter, &player, &work, 0, &cancel, 0)
            .unwrap();
        assert!(adapter.calls.is_empty());
    }

    #[test]
    fn chosen_music_outlives_its_work_rule_only_until_another_rule_starts() {
        let mut adapter = Fake {
            calls: vec![],
            fail_play: false,
        };
        let mut controller = Controller::default();
        let player = Player {
            id: "browser:music.youtube.com".into(),
            playing: Some(true),
            can_play: true,
            can_open_uri: true,
            track_id: "chosen".into(),
            ..Player::default()
        };
        let cancel = Arc::new(AtomicU64::new(0));
        let play = |rule: &str, list: &str| Decision::Play {
            rule_id: rule.into(),
            name: rule.into(),
            playlist: Some(format!("https://music.youtube.com/playlist?list={list}")),
        };
        let code = play("code", "PLcode");
        controller.observe_work_rule(&code, true);
        controller.choose_music(&player.id);
        // Covers a pending rule, a saved setting and a retry after an error.
        for _ in 0..2 {
            controller
                .apply(&mut adapter, &player, &code, 0, &cancel, 0)
                .unwrap();
        }
        assert!(adapter.calls.is_empty() && controller.has_chosen_music());

        let mail = play("mail", "PLmail");
        controller.observe_work_rule(&mail, false);
        controller.observe_work_rule(&code, true);
        assert!(controller.has_chosen_music(), "a brief switch keeps it");
        for (rule, list) in [(&mail, "PLmail"), (&code, "PLcode")] {
            controller.observe_work_rule(rule, true);
            assert!(!controller.has_chosen_music());
            controller
                .apply(&mut adapter, &player, rule, 0, &cancel, 0)
                .unwrap();
            assert!(adapter.calls.last().unwrap().ends_with(list));
        }
    }
}
