//! Opening Deskody when the user logs in. macOS keeps the setting, not Deskody: the user can
//! also change it in System Settings.
use crate::model::{err, Result};
use serde::Serialize;

#[derive(Clone, Copy, Debug, Serialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum LoginStart {
    Off,
    On,
    /// Switched off in System Settings, where only the user can allow it again.
    Blocked,
}

#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
trait System {
    /// None where this is not supported.
    fn state(&self) -> Option<LoginStart>;
    fn set(&self, enabled: bool);
    fn open_settings(&self);
}

#[cfg_attr(not(target_os = "macos"), allow(dead_code))]
/// `stays` is false for an application on a disk image: macOS would remember that path.
fn change(system: &impl System, stays: bool, enabled: bool) -> Result<Option<LoginStart>> {
    if system.state().is_none() {
        return Ok(None);
    }
    if enabled && !stays {
        return Err(err(
            "Önce Deskody’yi Uygulamalar klasörüne taşıyıp oradan aç.",
        ));
    }
    // macOS reports an entry that is already gone or blocked as an error, so ask what it kept.
    system.set(enabled);
    let state = system.state();
    match state {
        Some(LoginStart::Blocked) if enabled => system.open_settings(),
        Some(LoginStart::Off) if enabled => return Err(err("Açılışta başlatma ayarlanamadı.")),
        Some(LoginStart::On) if !enabled => return Err(err("Açılışta başlatma ayarlanamadı.")),
        _ => {}
    }
    Ok(state)
}

#[cfg(target_os = "macos")]
struct Native;
#[cfg(target_os = "macos")]
unsafe extern "C" {
    fn mo_login_start() -> i32;
    fn mo_set_login_start(enabled: bool);
    fn mo_open_login_settings();
}
#[cfg(target_os = "macos")]
impl System for Native {
    fn state(&self) -> Option<LoginStart> {
        match unsafe { mo_login_start() } {
            1 => Some(LoginStart::Off),
            2 => Some(LoginStart::On),
            3 => Some(LoginStart::Blocked),
            _ => None,
        }
    }
    fn set(&self, enabled: bool) {
        unsafe { mo_set_login_start(enabled) }
    }
    fn open_settings(&self) {
        unsafe { mo_open_login_settings() }
    }
}

/// None where Deskody cannot start by itself. Talks to a system service: not on the main thread.
pub fn get() -> Option<LoginStart> {
    #[cfg(target_os = "macos")]
    return Native.state();
    #[cfg(not(target_os = "macos"))]
    None
}

pub fn set(_enabled: bool) -> Result<Option<LoginStart>> {
    #[cfg(target_os = "macos")]
    {
        let stays = std::env::current_exe().is_ok_and(|path| crate::updates::replaceable(&path));
        change(&Native, stays, _enabled)
    }
    #[cfg(not(target_os = "macos"))]
    Ok(None)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::{Cell, RefCell};

    struct Fake {
        state: Cell<Option<LoginStart>>,
        accepts: bool,
        calls: RefCell<Vec<&'static str>>,
    }
    impl Fake {
        fn new(state: Option<LoginStart>) -> Self {
            Self {
                state: Cell::new(state),
                accepts: true,
                calls: RefCell::default(),
            }
        }
    }
    impl System for Fake {
        fn state(&self) -> Option<LoginStart> {
            self.state.get()
        }
        fn set(&self, enabled: bool) {
            self.calls
                .borrow_mut()
                .push(if enabled { "on" } else { "off" });
            // Only System Settings can lift a block.
            if self.accepts && !(enabled && self.state.get() == Some(LoginStart::Blocked)) {
                self.state.set(Some(if enabled {
                    LoginStart::On
                } else {
                    LoginStart::Off
                }));
            }
        }
        fn open_settings(&self) {
            self.calls.borrow_mut().push("settings");
        }
    }

    #[test]
    fn switches_on_and_off_and_reports_what_the_system_kept() {
        let system = Fake::new(Some(LoginStart::Off));
        assert_eq!(change(&system, true, true).unwrap(), Some(LoginStart::On));
        assert_eq!(change(&system, true, false).unwrap(), Some(LoginStart::Off));
        assert_eq!(*system.calls.borrow(), ["on", "off"]);
    }

    #[test]
    fn repeating_the_current_choice_is_not_an_error() {
        // macOS refuses to remove an entry that is already gone.
        let system = Fake {
            accepts: false,
            ..Fake::new(Some(LoginStart::Off))
        };
        assert_eq!(change(&system, true, false).unwrap(), Some(LoginStart::Off));
    }

    #[test]
    fn an_entry_blocked_in_system_settings_leads_the_user_there() {
        let system = Fake {
            accepts: false,
            ..Fake::new(Some(LoginStart::Blocked))
        };
        assert_eq!(
            change(&system, true, true).unwrap(),
            Some(LoginStart::Blocked)
        );
        assert_eq!(*system.calls.borrow(), ["on", "settings"]);
    }

    #[test]
    fn a_refusal_is_an_error() {
        let system = Fake {
            accepts: false,
            ..Fake::new(Some(LoginStart::Off))
        };
        assert!(change(&system, true, true).is_err());
    }

    #[test]
    fn an_application_that_will_not_stay_in_place_is_not_registered() {
        let system = Fake::new(Some(LoginStart::Off));
        assert!(change(&system, false, true)
            .unwrap_err()
            .to_string()
            .contains("Uygulamalar"));
        assert!(system.calls.borrow().is_empty());
        // Switching off is always possible.
        system.state.set(Some(LoginStart::On));
        assert_eq!(
            change(&system, false, false).unwrap(),
            Some(LoginStart::Off)
        );
    }

    #[test]
    fn unsupported_systems_stay_untouched() {
        let system = Fake::new(None);
        assert_eq!(change(&system, true, true).unwrap(), None);
        assert!(system.calls.borrow().is_empty());
    }
}
