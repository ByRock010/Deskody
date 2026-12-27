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
