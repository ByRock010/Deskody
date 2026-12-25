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
    fn mo_free(pointer: *mut c_char);
}

#[derive(Default)]
pub struct MacOs {
    browser_cache: Option<(String, String, Instant, Option<String>)>,
    automation: String,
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
        if matches!(
            context.app_id.as_str(),
            "com.apple.Safari"
                | "com.google.Chrome"
                | "com.brave.Browser"
                | "com.microsoft.edgemac"
                | "com.vivaldi.Vivaldi"
                | "company.thebrowser.Browser"
        ) {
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
            "settings" => {
                process::run("/usr/bin/open", &["x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"], Duration::from_secs(2))?;
                Ok(())
            }
            _ => Err(err("Bilinmeyen izin")),
        }
    }
    fn players(&mut self, _: &Settings) -> Result<Vec<Player>> {
        let output = script(
            r#"function run(){
              let result=[];
              for(const id of ['com.spotify.client','com.apple.Music']) {
                const a=Application(id); if(!a.running())continue;
                const state=a.playerState(); let track='',artist='',trackId='',artwork=null,duration=null,position=null;
                try { const t=a.currentTrack; track=t.name();artist=t.artist();trackId=String(id==='com.spotify.client'?t.id():t.persistentID());duration=t.duration();
                  // Spotify exposes duration in milliseconds despite older sdef text saying seconds.
                  if(id==='com.spotify.client')duration/=1000;
                  if(id==='com.spotify.client')artwork=t.artworkUrl();
                  position=a.playerPosition();
                }catch(_){}
                result.push({id,name:id==='com.spotify.client'?'Spotify':'Apple Music',playing:state==='playing',volume:a.soundVolume()/100,track,artist,trackId,artwork,duration,position,sampledAt:Date.now()/1000,canSeek:!!trackId && !trackId.startsWith('spotify:ad:') && duration>0,canNext:!!trackId && !trackId.startsWith('spotify:ad:'),canPrevious:!!trackId && !trackId.startsWith('spotify:ad:'),canPlay:true,canPause:true,canOpenUri:id==='com.spotify.client'});
              } return JSON.stringify(result);
            }"#,
            &[],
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
        };
        script(
            r#"function run(args) {
          const a=Application(args[0]); if(!a.running())throw Error('Oynatıcı kapalı');
          if(args[1]==='next')a.nextTrack();
          else if(args[1]==='previous')a.previousTrack();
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
fn ensure_player(player: &str) -> Result<()> {
    if matches!(player, "com.spotify.client" | "com.apple.Music") {
        Ok(())
    } else {
        Err(err(
            "Bu macOS oynatıcısı doğrudan kontrol edilemiyor; manuel medya tuşunu kullanın",
        ))
    }
}
