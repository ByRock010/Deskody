//! In-app updates. State and rules only; `desktop.rs` talks to the updater plugin.
use serde::Serialize;
use std::{
    path::Path,
    sync::{Mutex, MutexGuard},
};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum Phase {
    #[default]
    Idle,
    Downloading,
    Installing,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateStatus {
    /// The newer version on offer, if any.
    pub version: Option<String>,
    pub phase: Phase,
    /// Percent of the download, when the server reports a size.
    pub progress: Option<u8>,
    pub error: Option<String>,
}

#[derive(Default)]
pub struct Updates(Mutex<UpdateStatus>);

impl Updates {
    fn lock(&self) -> MutexGuard<'_, UpdateStatus> {
        self.0
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }
    pub fn get(&self) -> UpdateStatus {
        self.lock().clone()
    }
    /// Records the result of a check. Returns whether anything changed.
    pub fn offer(&self, version: Option<String>) -> bool {
        let mut status = self.lock();
        if status.phase != Phase::Idle || status.version == version {
            return false;
        }
        *status = UpdateStatus {
            version,
            ..Default::default()
        };
        true
    }
    /// Claims the only running installation.
    pub fn begin(&self) -> bool {
        let mut status = self.lock();
        if status.phase != Phase::Idle {
            return false;
        }
        status.phase = Phase::Downloading;
        status.error = None;
        true
    }
    /// Takes the bytes received so far. Returns whether the shown percentage changed.
    pub fn progress(&self, received: u64, total: Option<u64>) -> bool {
        let percent = total
            .filter(|total| *total > 0)
            .map(|total| (received.saturating_mul(100) / total).min(100) as u8);
        let mut status = self.lock();
        let changed = status.progress != percent;
        status.progress = percent;
        changed
    }
    pub fn installing(&self) {
        let mut status = self.lock();
        status.phase = Phase::Installing;
        status.progress = None;
    }
    pub fn fail(&self, error: String) {
        let mut status = self.lock();
        status.phase = Phase::Idle;
        status.progress = None;
        status.error = Some(error);
    }
}

/// Whether the application can be replaced where it is. macOS runs a freshly downloaded
/// application from a read-only copy, and a mounted disk image is read-only too.
pub fn replaceable(executable: &Path) -> bool {
    !executable.starts_with("/Volumes")
        && !executable
            .components()
            .any(|part| part.as_os_str() == "AppTranslocation")
}

#[cfg(all(feature = "desktop", target_os = "macos"))]
pub mod plugin {
    use super::*;
    use crate::runtime::Service;
    use std::time::Duration;
    use tauri::{AppHandle, Emitter, Manager};
    use tauri_plugin_updater::{Error, UpdaterExt};

    const CHECK_ERROR: &str =
        "Güncelleme denetlenemedi. İnternet bağlantını kontrol edip yeniden dene.";
    const INSTALL_ERROR: &str = "Güncelleme kurulamadı. Deskody’nin önceki sürümü duruyor.";
    /// Set for the process that replaces this one, so it opens the window again.
    const RESTARTED: &str = "DESKODY_UPDATED";

    /// Looks for a new version soon after the start and then a few times a day.
    pub fn watch(app: &AppHandle) {
        // A development build is always "older" than the release it would be replaced by.
        if cfg!(debug_assertions) {
            return;
        }
        let app = app.clone();
        tauri::async_runtime::spawn(async move {
            tokio::time::sleep(Duration::from_secs(15)).await;
            loop {
                // Being offline is not worth a message; the next round tries again.
                let _ = check(&app).await;
                tokio::time::sleep(Duration::from_secs(6 * 60 * 60)).await;
            }
        });
    }

    fn publish(app: &AppHandle) {
        let _ = app.emit("deskody://update", app.state::<Updates>().get());
        crate::desktop::publish_menu(app);
    }

    async fn find(app: &AppHandle) -> Result<Option<tauri_plugin_updater::Update>, String> {
        let find = async { app.updater()?.check().await };
        match tokio::time::timeout(Duration::from_secs(30), find).await {
            Ok(Ok(update)) => Ok(update),
            Ok(Err(error)) => {
                eprintln!("Güncelleme denetimi: {error}");
                Err(CHECK_ERROR.into())
            }
            Err(_) => Err(CHECK_ERROR.into()),
        }
    }

    pub async fn check(app: &AppHandle) -> Result<UpdateStatus, String> {
        let version = find(app).await?.map(|update| update.version);
        let updates = app.state::<Updates>();
        if updates.offer(version) {
            publish(app);
        }
        Ok(updates.get())
    }

    /// Installs the newest version and restarts. Failures end up in the status.
    pub async fn install(app: &AppHandle) {
        let updates = app.state::<Updates>();
        if !updates.begin() {
            return;
        }
        publish(app);
        if let Err(error) = replace(app, &updates).await {
            updates.fail(error);
            publish(app);
            return;
        }
        // Returns the player's volume and stops the worker, as quitting does.
        app.state::<Service>().stop().await;
        std::env::set_var(RESTARTED, "1");
        app.request_restart();
    }

    async fn replace(app: &AppHandle, updates: &Updates) -> Result<(), String> {
        let executable = std::env::current_exe().map_err(|_| INSTALL_ERROR)?;
        if !replaceable(&executable) {
            return Err(
                "Güncellemek için Deskody’yi Uygulamalar klasörüne taşıyıp oradan aç.".into(),
            );
        }
        let update = find(app).await?.ok_or(CHECK_ERROR)?;
        let mut received = 0;
        let package = update
            .download(
                |chunk, total| {
                    received += chunk as u64;
                    if updates.progress(received, total) {
                        publish(app);
                    }
                },
                || (),
            )
            .await
            .map_err(|error| {
                eprintln!("Güncelleme indirme: {error}");
                match error {
                    Error::Reqwest(_) | Error::Network(_) | Error::Io(_) => {
                        "Güncelleme indirilemedi. İnternet bağlantını kontrol edip yeniden dene."
                    }
                    _ => "Güncelleme doğrulanamadı ve kurulmadı.",
                }
            })?;
        updates.installing();
        publish(app);
        // May ask for an administrator on the main thread, so it must wait on another one.
        tauri::async_runtime::spawn_blocking(move || update.install(package))
            .await
            .map_err(|_| INSTALL_ERROR)?
            .map_err(|error| {
                eprintln!("Güncelleme kurulumu: {error}");
                match error {
                    Error::PreviousAppNotRestored(path) => {
                        format!(
                            "Güncelleme kurulamadı. Önceki sürüm şurada: {}",
                            path.display()
                        )
                    }
                    _ => INSTALL_ERROR.into(),
                }
            })
    }

    /// Whether this process was started by an update. Child processes must not inherit it.
    pub fn restarted() -> bool {
        let restarted = std::env::var_os(RESTARTED).is_some();
        std::env::remove_var(RESTARTED);
        restarted
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_one_installation_runs_and_a_check_does_not_disturb_it() {
        let updates = Updates::default();
        assert!(!updates.offer(None));
        assert!(updates.offer(Some("9.8.7".into())));
        assert!(!updates.offer(Some("9.8.7".into())));
        assert!(updates.begin());
        assert!(!updates.begin());
        assert!(!updates.offer(None));
        assert_eq!(updates.get().version.as_deref(), Some("9.8.7"));
        assert_eq!(updates.get().phase, Phase::Downloading);
    }

    #[test]
    fn progress_is_reported_once_per_percent() {
        let updates = Updates::default();
        updates.begin();
        assert!(!updates.progress(10, None));
        assert_eq!(updates.get().progress, None);
        assert!(updates.progress(1, Some(200)));
        assert!(!updates.progress(1, Some(200)));
        assert!(updates.progress(50, Some(200)));
        assert_eq!(updates.get().progress, Some(25));
        assert!(updates.progress(1000, Some(200)));
        assert_eq!(updates.get().progress, Some(100));
        updates.installing();
        assert_eq!(updates.get().phase, Phase::Installing);
        assert_eq!(updates.get().progress, None);
    }

    #[test]
    fn a_failure_keeps_the_offer_and_a_new_attempt_clears_it() {
        let updates = Updates::default();
        updates.offer(Some("9.8.7".into()));
        updates.begin();
        updates.progress(100, Some(200));
        updates.fail("Olmadı".into());
        let status = updates.get();
        assert_eq!(status.version.as_deref(), Some("9.8.7"));
        assert_eq!((status.phase, status.progress), (Phase::Idle, None));
        assert_eq!(status.error.as_deref(), Some("Olmadı"));
        assert!(updates.begin());
        assert_eq!(updates.get().error, None);
        // Progress starts over with the new attempt.
        updates.progress(100, Some(200));
        assert_eq!(updates.get().progress, Some(50));
    }

    #[test]
    fn serializes_for_the_interface() {
        let updates = Updates::default();
        updates.begin();
        assert_eq!(
            serde_json::to_value(updates.get()).unwrap(),
            serde_json::json!({"version": null, "phase": "downloading", "progress": null, "error": null})
        );
    }

    #[test]
    fn read_only_copies_cannot_be_replaced() {
        for (path, expected) in [
            ("/Applications/Deskody.app/Contents/MacOS/deskody", true),
            (
                "/Users/a/Applications/Deskody.app/Contents/MacOS/deskody",
                true,
            ),
            ("/Volumes/Deskody/Deskody.app/Contents/MacOS/deskody", false),
            (
                "/private/var/folders/x/T/AppTranslocation/1/d/Deskody.app/Contents/MacOS/deskody",
                false,
            ),
        ] {
            assert_eq!(replaceable(Path::new(path)), expected, "{path}");
        }
    }
}
