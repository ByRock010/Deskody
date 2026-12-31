use super::*;
use crate::{process, spotify_desktop};
use std::{
    ffi::{c_char, CStr, CString},
    time::{Duration, Instant},
};

unsafe extern "C" {
    fn mo_context(excluded: *const c_char) -> *mut c_char;
    fn mo_accessibility() -> bool;
    fn mo_audio_supported() -> bool;
    fn mo_request_accessibility();
    fn mo_media_key();
    fn mo_automation(bundle: *const c_char) -> i32;
    fn mo_request_automation(bundle: *const c_char);
    fn mo_default_browser() -> *mut c_char;
    fn mo_audio_permission() -> i32;
    fn mo_request_audio();
    fn mo_free(pointer: *mut c_char);
}

#[derive(Default)]
pub struct MacOs {
    browser_cache: Option<(String, String, Instant, Option<String>)>,
    automation: String,
    /// The introduction is open: nothing in the background may trigger a macOS prompt.
    introducing: bool,
}

const SPOTIFY: &str = "com.spotify.client";
const SCRIPTED_BROWSERS: [&str; 6] = [
    "com.apple.Safari",
    "com.google.Chrome",
    "com.brave.Browser",
    "com.microsoft.edgemac",
    "com.vivaldi.Vivaldi",
    "company.thebrowser.Browser",
];

fn consent(state: i32) -> Consent {
    match state {
        1 => Consent::Granted,
        2 => Consent::Denied,
        _ => Consent::Undetermined,
    }
}

/// Last known answer; never prompts or blocks.
fn automation(bundle: &str) -> Consent {
    CString::new(bundle).map_or(Consent::Undetermined, |id| {
        consent(unsafe { mo_automation(id.as_ptr()) })
    })
}

fn request_automation(bundle: &str) -> Result<()> {
    let id = CString::new(bundle).map_err(|_| err("Bilinmeyen izin"))?;
    unsafe { mo_request_automation(id.as_ptr()) };
    Ok(())
}

/// Default browser as (bundle identifier, name), if its tab can be read.
fn default_browser() -> Option<(String, String)> {
    let value = unsafe {
        let pointer = mo_default_browser();
        if pointer.is_null() {
            return None;
        }
        let value = CStr::from_ptr(pointer).to_string_lossy().into_owned();
        mo_free(pointer);
        value
    };
    let (id, name) = value.split_once('\n')?;
    SCRIPTED_BROWSERS
        .contains(&id)
        .then(|| (id.to_owned(), name.to_owned()))
}

fn script(code: &str, args: &[&str]) -> Result<String> {
    let mut command = vec!["-l", "JavaScript", "-e", code];
    command.extend_from_slice(args);
    process::run("/usr/bin/osascript", &command, Duration::from_secs(4))
}

impl Platform for MacOs {
    fn context(&mut self, settings: &Settings) -> Result<Context> {
        let excluded = if settings.provider == Provider::Spotify {
            "com.spotify.client"
        } else {
            &settings.target_player
        };
        let excluded = CString::new(excluded).map_err(|_| err("Geçersiz oynatıcı kimliği"))?;
        // Native returns an owned UTF-8 JSON buffer; copy before releasing it exactly once.
        let mut context: Context = unsafe {
            let pointer = mo_context(excluded.as_ptr());
            if pointer.is_null() {
                return Err(err("Aktif pencere okunamadı"));
            }
            let parsed = serde_json::from_slice(CStr::from_ptr(pointer).to_bytes());
            mo_free(pointer);
            parsed?
        };
        context.is_browser = browser_app(&context.app_id, &context.app);
        // Fixed allowlist: user data is passed as argv, never interpolated into scripts.
        if SCRIPTED_BROWSERS.contains(&context.app_id.as_str())
            && (settings.onboarding_done || automation(&context.app_id) == Consent::Granted)
        {
            let cached = self.browser_cache.as_ref().filter(|(id, title, time, _)| {
                id == &context.app_id
                    && title == &context.title
                    && time.elapsed() < Duration::from_secs(3)
            });
            if let Some((_, _, _, url)) = cached {
                context.url = url.clone().or(context.url);
            } else {
                let result = script("function run(a) { const b=Application(a[0]); if(!b.running() || b.windows.length===0)return ''; return a[0]==='com.apple.Safari' ? b.windows[0].currentTab.url() : b.windows[0].activeTab.url(); }", &[&context.app_id]);
                let url = match result {
                    Ok(u) if !u.is_empty() => Some(u),
                    Ok(_) => None,
                    Err(e) => {
                        self.automation = e.to_string();
                        None
                    }
                };
                self.browser_cache = Some((
                    context.app_id.clone(),
                    context.title.clone(),
                    Instant::now(),
                    url.clone(),
                ));
                context.url = url.or(context.url);
            }
        }
        Ok(context)
    }
    fn permissions(&self) -> Permissions {
        Permissions {
            accessibility: unsafe { mo_accessibility() },
            automation: if self.automation.is_empty() {
                "Spotify ve tarayıcı erişimi ilk kullanımda macOS tarafından sorulur".into()
            } else {
                self.automation.clone()
            },
            platform: "macOS".into(),
            capabilities: vec![
                Capability {
                    name: "Aktif uygulama".into(),
                    available: true,
                    detail: "NSWorkspace; pencere ve dosya için Erişilebilirlik izni".into(),
                },
                Capability {
                    name: "Tarayıcı sekmesi".into(),
                    available: true,
                    detail: "Safari/Chromium: Automation izni; Firefox: tarayıcı eklentisi".into(),
                },
                Capability {
                    name: "Diğer uygulama sesi".into(),
                    available: unsafe { mo_audio_supported() },
                    detail:
                        "macOS 14.2+ CoreAudio çıkış oturumları; sessiz akış da aktif sayılabilir"
                            .into(),
                },
                Capability {
                    name: "Çubukları müzikle eşleştir".into(),
                    available: unsafe { mo_audio_supported() },
                    detail: "macOS 14.2+ ve sistem sesi izni gerekir. Mikrofon kullanılmaz.".into(),
                },
                Capability {
                    name: "Yumuşak geçiş".into(),
                    available: true,
                    detail: "Spotify ve Apple Music uygulama ses seviyesi".into(),
                },
            ],
            grants: self.grants(),
        }
    }
    fn request_permission(&self, kind: &str) -> Result<()> {
        match kind {
            "accessibility" => {
                // macOS ties the grant to the code signature. After an update of an ad-hoc
                // signed app, System Settings still shows the old grant as enabled although
                // it no longer applies. Drop that stale record so the prompt creates a valid
                // one. Development builds must not touch the installed app's record.
                let bundled = std::env::current_exe()
                    .is_ok_and(|path| path.to_string_lossy().contains(".app/Contents/MacOS/"));
                if bundled && !unsafe { mo_accessibility() } {
                    let _ = process::run(
                        "/usr/bin/tccutil",
                        &["reset", "Accessibility", "dev.musicoptimizer.desktop"],
                        Duration::from_secs(4),
                    );
                }
                unsafe {
                    mo_request_accessibility();
                }
                Ok(())
            }
            "automation" => {
                script("function run(){ const s=Application('com.spotify.client'); return s.running() ? s.playerState() : 'Spotify uygulamasını açın'; }", &[])?;
                Ok(())
            }
            "spotify" => request_automation(SPOTIFY),
            "browser" => {
                let (id, _) = default_browser().ok_or_else(|| err("Bilinmeyen izin"))?;
                request_automation(&id)
            }
            "audio" => {
                unsafe { mo_request_audio() };
                Ok(())
            }
            "settings" | "settingsAutomation" | "settingsAudio" => {
                let pane = match kind {
                    "settingsAutomation" => "Privacy_Automation",
                    "settingsAudio" => "Privacy_AudioCapture",
                    _ => "Privacy_Accessibility",
                };
                let url = format!("x-apple.systempreferences:com.apple.preference.security?{pane}");
                process::run("/usr/bin/open", &[&url], Duration::from_secs(2))?;
                Ok(())
            }
            _ => Err(err("Bilinmeyen izin")),
        }
    }
    fn players(&mut self, settings: &Settings) -> Result<Vec<Player>> {
        self.introducing = !settings.onboarding_done;
        let mut ids = vec![SPOTIFY, "com.apple.Music"];
        // The introduction explains each permission before macOS asks for it.
        if self.introducing {
            ids.retain(|id| automation(id) == Consent::Granted);
        }
        if ids.is_empty() {
            return Ok(vec![]);
        }
        let output = script(
            r#"function run(ids){
              let result=[];
              for(const id of ids) {
                const a=Application(id); if(!a.running())continue;
                const state=a.playerState(); let track='',artist='',trackId='',artwork=null,duration=null,position=null,shuffle=null,repeat=null;
                try { const t=a.currentTrack; track=t.name();artist=t.artist();trackId=String(id==='com.spotify.client'?t.id():t.persistentID());duration=t.duration();
                  // Spotify exposes duration in milliseconds despite older sdef text saying seconds.
                  if(id==='com.spotify.client')duration/=1000;
                  if(id==='com.spotify.client')artwork=t.artworkUrl();
                  position=a.playerPosition();
                  // `repeating` is also false while one song repeats, so only on and off are offered.
                  if(id==='com.spotify.client'){shuffle=a.shuffling();repeat=a.repeating()?'all':'off';}
                }catch(_){}
                result.push({id,name:id==='com.spotify.client'?'Spotify':'Apple Music',playing:state==='playing',volume:a.soundVolume()/100,track,artist,trackId,artwork,duration,position,shuffle,repeat,sampledAt:Date.now()/1000,canSeek:!!trackId && !trackId.startsWith('spotify:ad:') && duration>0,canNext:!!trackId && !trackId.startsWith('spotify:ad:'),canPrevious:!!trackId && !trackId.startsWith('spotify:ad:'),canPlay:true,canPause:true,canOpenUri:id==='com.spotify.client',canQueue:id==='com.spotify.client' && !!trackId,canSave:id==='com.spotify.client' && trackId.startsWith('spotify:track:')});
              } return JSON.stringify(result);
            }"#,
            &ids,
        );
        match output {
            Ok(output) => {
                self.automation.clear();
                Ok(serde_json::from_str(&output)?)
            }
            Err(e) => {
                self.automation = e.to_string();
                Err(e)
            }
        }
    }
    fn play(&mut self, player: &str, uri: Option<&str>) -> Result<()> {
        ensure_player(player)?;
        if let Some(uri) = uri {
            if player != "com.spotify.client" {
                return Err(err("Bu oynatıcı liste açmayı desteklemiyor"));
            }
            spotify_desktop::play(uri)?;
        } else {
            script("function run(a){ const s=Application(a[0]); if(!s.running())throw Error('Oynatıcı kapalı'); s.play(); }", &[player])?;
        }
        Ok(())
    }
    fn pause(&mut self, player: &str) -> Result<()> {
        ensure_player(player)?;
        script(
            "function run(a){ const s=Application(a[0]); if(s.running())s.pause(); }",
            &[player],
        )?;
        Ok(())
    }
    fn volume(&mut self, player: &str, value: f64) -> Result<()> {
        ensure_player(player)?;
        let value = (value.clamp(0.0, 1.0) * 100.0).round().to_string();
        script("function run(a){ const s=Application(a[0]); if(s.running())s.soundVolume=Number(a[1]); }", &[player, &value])?;
        Ok(())
    }
    fn transport(&mut self, player: &str, action: &TransportAction) -> Result<()> {
        ensure_player(player)?;
        let (kind, value, track) = match action {
            TransportAction::Next => ("next", String::new(), String::new()),
            TransportAction::Previous => ("previous", String::new(), String::new()),
            TransportAction::Seek { position, track_id } => {
                ("seek", position.to_string(), track_id.clone())
            }
            TransportAction::Shuffle { .. } | TransportAction::Repeat { .. }
                if player != SPOTIFY =>
            {
                return Err(err("Oynatıcı bu medya kontrolünü desteklemiyor"));
            }
            TransportAction::Shuffle { on } => ("shuffling", on.to_string(), String::new()),
            TransportAction::Repeat { mode } => (
                "repeating",
                (*mode != Repeat::Off).to_string(),
                String::new(),
            ),
        };
        script(
            r#"function run(args) {
          const a=Application(args[0]); if(!a.running())throw Error('Oynatıcı kapalı');
          if(args[1]==='next')a.nextTrack();
          else if(args[1]==='previous')a.previousTrack();
          else if(args[1]==='shuffling'||args[1]==='repeating') {
            const wanted=args[2]==='true'; a[args[1]]=wanted;
            // Spotify applies it a moment later.
            for(let i=0;i<20&&a[args[1]]()!==wanted;i++)delay(.1);
            if(a[args[1]]()!==wanted)throw Error('Spotify bu ayarı değiştirmedi');
          }
          else {
            const id=String(args[0]==='com.spotify.client'?a.currentTrack.id():a.currentTrack.persistentID());
            if(id!==args[3])throw Error('Parça değişti; tekrar deneyin');
            const position=Number(args[2]); if(!Number.isFinite(position)||position<0)throw Error('Geçersiz oynatma konumu');
            a.playerPosition=position;
          }
        }"#,
            &[player, kind, &value, &track],
        )?;
        Ok(())
    }
    fn queue(&mut self, player: &str, uri: &str) -> Result<()> {
        if player != SPOTIFY {
            return Err(err("Bu oynatıcıda sıraya ekleme desteklenmiyor"));
        }
        spotify_desktop::queue(uri)
    }
    fn liked(&mut self, player: &Player) -> Option<bool> {
        if player.id != SPOTIFY {
            return None;
        }
        spotify_desktop::liked(&player.track_id).ok()
    }
    fn set_liked(&mut self, player: &str, track_id: &str, liked: bool) -> Result<()> {
        if player != SPOTIFY {
            return Err(err("Bu oynatıcıda beğenme desteklenmiyor"));
        }
        spotify_desktop::set_liked(track_id, liked)
    }
    fn playlists(&mut self, player: &str, track_id: &str) -> Result<Vec<Playlist>> {
        if player != SPOTIFY {
            return Err(err("Bu oynatıcıda listeye kaydetme desteklenmiyor"));
        }
        spotify_desktop::playlists(track_id)
    }
    fn save(&mut self, player: &str, track_id: &str, playlist: &str) -> Result<()> {
        if player != SPOTIFY {
            return Err(err("Bu oynatıcıda listeye kaydetme desteklenmiyor"));
        }
        spotify_desktop::save(track_id, playlist)
    }
    fn collection(&mut self, player: &str) -> Result<Vec<SavedMusic>> {
        if player != SPOTIFY {
            return Err(err("Bu oynatıcıda kitaplık desteklenmiyor"));
        }
        spotify_desktop::collection()
    }
    fn upcoming(&mut self, player: &str) -> Result<Vec<SavedMusic>> {
        if player != SPOTIFY {
            return Err(err("Bu oynatıcının sırası okunamıyor"));
        }
        spotify_desktop::upcoming()
    }
    fn suggestions(&mut self, player: &str, more: bool) -> Result<Vec<SavedMusic>> {
        if player != SPOTIFY {
            return Err(err("Bu oynatıcının önerileri okunamıyor"));
        }
        spotify_desktop::suggestions(more)
    }
    fn edit_queue(&mut self, player: &str, entry: &str, edit: &QueueEdit) -> Result<()> {
        if player != SPOTIFY {
            return Err(err("Bu oynatıcının sırası değiştirilemiyor"));
        }
        spotify_desktop::edit_queue(entry, edit)?;
        // A paused Spotify may skip without starting the song.
        if *edit == QueueEdit::Play {
            self.play(player, None)?;
        }
        Ok(())
    }
    fn media_key(&mut self) -> Result<()> {
        if !unsafe { mo_accessibility() } {
            return Err(err("Medya tuşu için Erişilebilirlik izni gerekli. Sistem izinleri bölümünde İzin ver’e basın."));
        }
        unsafe {
            mo_media_key();
        }
        Ok(())
    }
}
impl MacOs {
    fn grants(&self) -> Vec<Grant> {
        if !self.introducing {
            return vec![];
        }
        let mut grants = vec![Grant {
            kind: "spotify".into(),
            name: "Spotify".into(),
            state: automation(SPOTIFY),
        }];
        if let Some((id, name)) = default_browser() {
            grants.push(Grant {
                kind: "browser".into(),
                state: automation(&id),
                name,
            });
        }
        if unsafe { mo_audio_supported() } {
            grants.push(Grant {
                kind: "audio".into(),
                name: String::new(),
                state: consent(unsafe { mo_audio_permission() }),
            });
        }
        grants
    }
}
fn ensure_player(player: &str) -> Result<()> {
    if matches!(player, "com.spotify.client" | "com.apple.Music") {
        Ok(())
    } else {
        Err(err(
            "Bu macOS oynatıcısı doğrudan kontrol edilemiyor; manuel medya tuşunu kullanın",
        ))
    }
}
