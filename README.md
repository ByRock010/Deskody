# Deskody

**English** | [Türkçe](README.tr.md)

Music that follows your focus. Deskody is a macOS-first menu bar app built with Tauri v2, Rust and React/TypeScript, with Windows and Linux adapters. It follows your active application, document or browser tab and applies your music rules. Closing the main window keeps Deskody running; **Quit** in the menu bar exits it.

## Download for macOS

Download [Deskody 0.1.26 for macOS (Universal DMG)](https://github.com/ByRock010/Deskody/releases/download/v0.1.26/Deskody_macOS_universal.dmg). Open it, drag **Deskody** into **Applications**, then launch it from there. The build supports Apple Silicon and Intel Macs. Apple has notarized the app, so macOS only asks once whether to open it.

For YouTube Music, add the optional [Deskody Bridge](https://chromewebstore.google.com/detail/ckiclljanaepofdchcdbpfcgdhcepocg?hl=en) from the Chrome Web Store to Chrome, Edge or Brave, then follow the [pairing instructions](#browser-extension-and-youtube-music). If you loaded an earlier version by hand, remove it first: only one may be active.

## Updates

On macOS, versions after 0.1.20 update themselves. Deskody asks GitHub for a newer version shortly after it starts and every six hours. When there is one, the main window and the menu-bar menu offer it. **Update now** downloads, verifies and installs it, then reopens Deskody. Settings and pairing are kept, and nothing is installed until you choose to. **Settings → Check for updates** asks at once.

Version 0.1.20 and earlier need the DMG one last time. macOS may ask for permissions again after an update. Deskody Bridge is updated separately.

## Start with your Mac

On macOS 13 and later, turn on **Settings → Start with your Mac**, or choose it on the last step of the introduction. Deskody then starts in the background when you log in, without opening its window. It is off by default. macOS keeps this choice under **System Settings → General → Login Items**; if you turn it off there, turn it on again there.

## Language

Deskody starts in **English** by default, independently of the operating system language. Choose **Settings → Language → App language → Türkçe** to use Turkish. In Turkish, the same setting is **Ayarlar → Dil → Uygulama dili**.

Your choice is saved immediately and remembered across restarts. The main window and quick controls update together. Changing language does not interrupt music or save unrelated unfinished settings. User-created rule names, application names and track metadata stay as entered. Settings from older versions without a language preference default to English and retain existing rules.

The **English / Türkçe** links above switch between the two README files on GitHub.

## Development

Requirements: Node.js 22+, Rust 1.91+, and the [Tauri prerequisites](https://v2.tauri.app/start/prerequisites/) for your operating system.

```sh
npm ci
npm run desktop
```

Use `npm run dev` for a browser-only UI preview. The preview cannot control music; it stores draft settings in its own `localStorage`.

`scripts/run.mjs` finds the standard Rust installation on PATH. On macOS it uses the installed Command Line Tools, respecting an explicit `DEVELOPER_DIR`. It uses `.tools/cargo` when that project cache exists; fresh installations use the normal Cargo cache.

## Getting started

On a first installation, Deskody opens a short introduction: choose your music source, give one app a song, and try it. On macOS it then offers each permission separately (window and file names, browser tab, live notch bars), shows what it is for, and lets you skip any of them. Closing it halfway resumes next time; finishing or skipping it ends it for good. Updates never show it. Saving a rule there turns automation on and switches the starter rules off. You can also set everything up yourself:

1. Open the Spotify desktop app, sign in and select a track, or set up YouTube Music using the browser extension below.
2. Open **Settings → Permissions** and grant macOS Accessibility access. Approve Automation requests for the selected player/browser. Refresh after changing permissions; macOS may require restarting Deskody. If an update leaves Accessibility on but not working, choose **Grant permission** there and turn Deskody on again in the list.
3. In **Rules**, choose the applications or document/browser condition, action and optional song or music link. **Apply rule** saves immediately. Rule switches and deletion also save immediately; general settings and imported rules use **Save changes**.
4. Enable automation with the switch at the top of the window or in the menu bar. It is off by default.

An empty music link resumes the selected player's current music. Starter rules cover PDF documents, VS Code, Terminal, Xcode and Windows Terminal. Match your own playlists to these rules or create new ones.

With automation on, **Settings → Behavior → Pause when other media plays** also handles detected call audio. You can turn off individual rules in **Rules** and keep interruption protection active. When an interruption ends, Deskody resumes a matching track that it paused and can still verify. Use **Continue this time** to play through the interruption or **Stay quiet** to keep the music paused afterward.

On macOS, **Pause when the screen locks** in the same section pauses music when you lock the screen and continues the same track when you unlock it. It is off by default and needs automation to be on. Music you start while the screen is locked, with a media key or from your phone, is not paused.

**Music link** accepts Spotify tracks, playlists and albums, plus YouTube Music songs, playlists, radio and mixes. Links are only used with their matching music source. Deskody controls the selected player; it does not silently switch to YouTube Music when Spotify is closed.

The rule status area shows the latest work application, its identifier, document/tab details, controlled player and last rule event. This diagnostic context stays in memory. VS Code aliases such as `Code`, `Code.exe` and `com.microsoft.VSCode` are recognized.

### Find music for a rule

Save Spotify or YouTube Music as your source in **Settings**. In the desktop rule editor, select **Play music** and type at least two characters in **Search music**. Results mix songs, albums and playlists, plus YouTube videos with YouTube Music. Use the buttons below the field to see one kind only. Titles and artists appear immediately. Covers load separately, with a music icon for unavailable images. Click a result or use ↑/↓ and Enter. Selecting a result keeps the link field collapsed and leaves playback unchanged. **Apply rule** saves the link and its label.

If you can’t find what you want, or want to use a radio or mix, expand **Paste a link** below the search box. For a rule that already has a link, choose **Edit link**. Collapsing the field keeps its value.

- **Spotify** uses the running, signed-in Spotify app on macOS. With Spotify Web API enabled it uses your connected account instead. Windows and Linux require that connection for song search.
- **YouTube Music** searches the public catalogue without cookies. Results can differ from your personalized library. This unofficial interface may change. Playback still needs the paired Deskody Bridge and an open YouTube Music tab or PWA.

After a short typing pause Deskody sends the query to the selected service. It doesn’t save what you type. Music you play from the notch search appears in its recent list, which you can clear. Editing the link manually clears the label.

### Select multiple applications

In the rule editor, choose **Applications**, search the installed applications and select one or more checkboxes. A rule for **Visual Studio Code + Preview** uses the same music in both. Switching between selected applications does not restart an unchanged playlist. Returning to a rule for a single song plays it again if you chose other music in the meantime. Pause rules and other-media interruptions keep their priority.

The application catalogue is read when opening or refreshing the picker, without launching applications or requesting additional Accessibility/Admin access:

- macOS: bundles in `/Applications`, `/System/Applications` and `~/Applications`.
- Windows: Start menu executable shortcuts and App Paths.
- Linux: XDG `.desktop` entries.

Portable programs outside standard locations and some Windows Store applications may be missing. Add the last detected application or enter an identifier manually. Rules support 1–64 selected applications; missing/uninstalled applications are not automatically removed from existing rules. Legacy single-application rules remain supported.

## Quick controls

On macOS, a click on the menu-bar icon opens a native panel in the system's menu style, light or dark. It has what the [notch](#deskody-notch-macos) offers, also when the notch is turned off or on another display: the player with like, save, repeat and shuffle, suggested songs, up next, lyrics, search and your library. Up next, lyrics, search and the library take the place of the rules; the same button brings the rules back.

Toggle automation or individual rules, pin the current music to the application in front, return to automation after manually pausing, inspect errors, refresh or quit without opening the main window. Turning automation off leaves current music playing. Rule changes made while it is off are saved for later. Long rule lists scroll inside the panel. **Open Deskody** opens the main app explicitly. Escape or a click elsewhere closes the panel; the arrow keys and Return choose its entries.

Pausing in Deskody also blocks a play rule that is still waiting for the current work context to settle. The pause survives brief app switches and media interruptions. Choose **Resume automation** to hand control back immediately, or switch to a different work context and let it settle.

The macOS panel works in other Spaces and over fullscreen applications without activating Deskody. If the menu bar is hidden, move the pointer to the top of the screen. No webview is created for macOS quick controls. Windows and Linux use the React quick panel; Linux opens it from the tray menu's **Quick controls** item because tray click events are unavailable there. See [Tauri tray behavior](https://v2.tauri.app/learn/system-tray/).

The main window opens on first installation. With saved settings, later launches start in the menu bar. Reopening the app from Finder brings up the main window. Quick changes synchronize with the main window while preserving unrelated unsaved edits; opening Deskody does not replace the last external work context.

## Deskody Notch (macOS)

Move the pointer to the screen's top edge over your Mac's notch to reveal music
controls in a smoothly expanding black surface. It shows artwork, artist/track, seek, previous/play-pause/next, your active
rule and flow control. Move away to collapse it; returning during the short close
grace keeps it open. After pressing collapse, move away and return to reopen.
Using it leaves your current application and Space in place.

Click the **waveform** at the top left to open your rules; it is filled while flow control is on.
Turn flow control or any rule on or off by clicking its row. **Open Deskody** there leads to the
main window, where you add and edit rules. Each page of the notch closes with the button that
opened it.

Press the magnifying glass to search Spotify or YouTube Music, whichever is your saved
source. Type at least two characters to see songs, videos, albums and playlists together,
or choose one kind below the field. Spotify has no videos. Click a result, or use the arrow
keys and Return, to play it right away. Tab moves to the next kind. Escape clears the text, then returns to the controls. The keyboard goes back
to your application when search closes. Your choice keeps playing while the current rule
applies; another play rule starts its own music, and pause rules still apply.
The search conditions under **Find music for a rule** above also apply here.

Before you type, search lists what you **recently played** from it and your **favorites**.
Use the star on a result to add or remove a favorite. **Clear** empties the recent list.
Both lists stay on your computer.

The **books** button at the top left opens your **library**: the playlists and albums you saved in
Spotify or YouTube Music, your own included. Click one to play it. Type to filter by name or
owner, and press Tab to show only playlists or albums. YouTube Music lists recent activity first
and includes your liked music. It works with the Spotify app on this Mac and with YouTube Music when
you are signed in. Artists, podcasts and Spotify's Liked Songs are not listed.

These actions appear when your player supports them:

- **Add to queue** on a result, or Shift+Return, plays it after the current music without
  interrupting. Spotify accepts single songs only. In YouTube Music, albums and playlists
  work too and are added at the end of the songs you queued.
- **Up next** (at the bottom left) extends the notch with the songs that follow. Press it again to
  close it. It works with the Spotify app and with YouTube Music. Click a song to play it, or drag
  it to another place. Its buttons play it next or remove it; a right-click offers the same. In
  the Spotify app, the songs you skip this way stay in the queue.
- **Suggested songs** are the covers beside the title: your home page's first songs in YouTube
  Music, or songs from your Daily Mixes in the Spotify app. Point at one to see its name, click to
  play it, scroll sideways for more. A right-click also adds it to the queue. The small arrow above
  them brings the next ones.
- **Lyrics** (at the bottom right) shows the words of the current song in YouTube Music, when it has them.
- **Heart** likes the current song, or removes the like. It works with the Spotify app and
  with YouTube Music when you are signed in.
- **Plus** beside the heart saves the current song to one of your own playlists. Pick it from
  the list, or type to filter. The song you pressed it on is saved even if the next one starts
  meanwhile. It works with the Spotify app and with YouTube Music when you are signed in.
- **10-second skips** beside play move back or forward in the song. Press repeatedly to go further.
- **Repeat** and **shuffle** at the right are bright while on. In YouTube Music, repeat goes from
  off to the whole list, then to one song. The Spotify app does not tell Deskody when it repeats
  one song, so there the button only turns list repeat on and off. In YouTube Music, shuffle works
  like its own button and may move on to another song.
- **Pin** (in the bottom row) always plays the current music in the application you are
  using. Deskody updates that application's play rule or creates one. **Undo** is offered for
  a few seconds. If a pause rule or a more specific rule applies, nothing changes and Deskody names the rule.
  The pin is shown only while flow control is on.

YouTube Music needs Deskody Bridge 0.1.10 for the queue and the heart, 0.1.11 for saving to
a playlist, 0.1.13 for the library, 0.1.14 for repeat and shuffle and 0.1.16 for up next and lyrics.
Changing up next needs 0.1.17; with 0.1.16 it is only a list. Suggested songs need 0.1.21.
With the Spotify Web API you can use the queue, repeat and shuffle but not like or save songs
or open the library. Other players support none of them.

The compact state shows a cover and seven thin playback bars alongside the camera.
When tracks change, both notch views keep the previous cover visible briefly while
artwork loads, then crossfade to the new one. The compact bars change color with the
cover. If artwork stays unavailable, the notch fades to a music note and neutral bars.
Turn off **Show now playing when collapsed** in Settings → Deskody Notch to hide
these wings; hovering still opens the controls. These preferences save immediately
and survive restarts. The expanded layout is compact, with a gently damped opening
and a coordinated fade when closing. On
screens without a notch, it uses a virtual notch at the top center. It chooses one
notched display when available and recalculates placement when displays change.
Reduce Motion is respected; sleep/session suspension stops hover observation.

On macOS 14.2 or later, turn on **Settings → Deskody Notch → Sync bars to music**
to make the thin bars respond to bass through treble, including quieter sounds.
Start local Spotify or Apple Music playback and allow system audio access when macOS asks. For YouTube
Music, also choose the browser paired with Deskody Bridge under **YouTube Music
browser**. The browser shares audio across tabs, so other tabs can affect the bars.

This option is off by default. Deskody processes levels locally without using the
microphone, saving audio or sending it anywhere. Live bars settle when there is
no signal, including when permission is unavailable. Spotify Web API devices are
unsupported. Turn the option off to return to the decorative animation.

By default, the notch also appears above fullscreen apps and stays fixed during the Spaces
swipe animation on supported macOS versions. Switching Spaces preserves its open or collapsed
state. Turn off **Settings → Deskody Notch → Show in fullscreen apps** to keep it on desktop
Spaces only. Updating keeps the choice already saved on your Mac. This saves immediately without interrupting playback.
Seeking previews the time while dragging and keeps the requested position while the
player confirms it.

Enable or disable it in **Settings → Deskody Notch** or **Show notch** in the menu
bar menu. The preference saves immediately and survives restarts. Spotify and
YouTube Music use the same selected-player integration as the other media controls;
no additional extension update is needed for this notch release. See
[implementation and test limits](docs/NOTCH.md). Windows/Linux retain their quick panel.

## Now playing controls

The main window and quick controls show album artwork, track/artist, elapsed/total time, a seek bar and previous/play-pause/next buttons. Controls target the selected player without activating its window. Seeking a paused track keeps it paused; skipping does not restart the rule's playlist. Unsupported controls (including restricted/ad/live playback) are disabled when the player reports that limitation. Covers unavailable offline use a music icon.

- **Spotify on macOS:** the running desktop app's JXA interface supplies metadata and transport controls; no extension, Premium or Developer Client ID is required for this local route. Spotify's own playback restrictions still apply.
- **Spotify on Windows:** GSMTC supplies artwork, timeline and supported transport controls. No extension or Web API is needed for these controls. Starting a particular content link from a rule still requires Web API.
- **YouTube Music on macOS/Windows:** update to **Deskody Bridge 0.1.7+**, reload the extension and refresh the open YTM tab/PWA. Existing pairing is retained. Older extensions retain play/pause, but cannot provide the new controls.

Position updates more frequently while controls are visible; hidden windows do not keep that faster polling alive. See [media integration details and limits](docs/MEDIA-CONTROLS.md).

## Platform capabilities

| Capability | macOS | Windows | Linux |
| --- | --- | --- | --- |
| Active application/window | NSWorkspace + AX | Win32 + UIAutomation | X11/EWMH, Sway, Hyprland |
| Browser URL | Safari/Chromium JXA or extension | UIAutomation or extension | Extension |
| Spotify play/pause | AppleScript/JXA | GSMTC | MPRIS |
| Start Spotify content | Spotify's bundled CLI or Web API | **Web API required** | MPRIS OpenUri when supported, or Web API |
| Other players | Apple Music; YouTube Music extension | Selected GSMTC session; YTM extension | Selected MPRIS session; YTM extension |
| Volume fades | Spotify/Apple Music player volume | Spotify WASAPI session | MPRIS Volume when supported |
| Other media detection | CoreAudio output processes on macOS 14.2+ | WASAPI peak meter + GSMTC | MPRIS playback state |
| Manual media key | CGEvent system media event | SendInput | X11 XTest; limited on Wayland |

The browser extension detects other audible tabs and YouTube Music playback on all platforms. A global media toggle is sent **only by an explicit user command**, never as an autonomous pause with an unknown target/state.

### Platform limits

- Generic Wayland does not expose all active windows/URLs. Sway and Hyprland adapters are provided; application rules are unavailable on GNOME/KDE Wayland. Foreground browser rules can use the extension. XWayland data is not treated as a complete view of Wayland windows.
- macOS 14.2+ uses CoreAudio activity for native apps and for the Phone/FaceTime audio Deskody can identify. The Mac needs to receive the iPhone call and expose its audio as a call process. A paired Bridge reports playing browser tabs independently of open pages. Without the Bridge, CoreAudio browser activity can include silent open streams. Interruption detection reads activity flags only. The optional live notch bars measure audio separately in memory.
- Linux does not meter raw non-MPRIS system audio. Windows WASAPI checks the default multimedia output; non-GSMTC audio on another device may be missed.
- When the YTM extension player is selected, native browser audio sessions are excluded to avoid interrupting itself. The extension detects other audible browser tabs. One paired browser profile is supported at a time; with multiple YTM tabs, the first selected/playing one is retained.
- Fade duration is a target, subject to AppleScript, D-Bus, browser and network latency. System master volume is never changed. Unsupported players receive direct play/pause.
- `MPRemoteCommandCenter` receives commands for your own application; it is not a general controller for other apps. See [Apple's documentation](https://developer.apple.com/documentation/mediaplayer/remote-command-center-events).
- Deskody does not require Windows administrator access. Windows may restrict UIAutomation access to elevated applications.
- “Focus” refers to music automation, not the OS notification/Do Not Disturb setting.

## Spotify desktop playback

On macOS, Spotify track, playlist and album links work without Premium, a Developer Client ID or an extension. Shared `?si=...` parameters are accepted. Spotify must already be running and signed in.

Deskody starts content using the running Spotify app's bundled `spotify_cli` when this Mac is the selected Spotify Connect device or nothing is playing on any device. If another device is active, choose this Mac in Spotify when you want to listen here. Pause, resume and volume use AppleScript.

Spotify must be up to date and include this helper (verified client: 1.2.99.317). If unavailable, Deskody asks you to update Spotify instead of falling back to a method that activates its window. Spotify's account, advertising and content restrictions still apply. See [implementation research and test limits](docs/SPOTIFY.md).

### Optional Spotify Web API

Not needed for native macOS playback. On Windows, use it to start a specific track/playlist/album: GSMTC controls the existing session but cannot select content.

1. Create a Spotify Developer application and meet its account/application access requirements.
2. Register exactly `http://127.0.0.1:43828/callback` as the redirect URI.
3. Enable **Spotify Web API** in Settings, enter the Client ID and save. No client secret is used.
4. Connect your Spotify account and authorize in the system browser.
5. Select and save this computer's Spotify device. Play a track first if the device is missing.

The implementation uses PKCE S256, random OAuth state, a single two-minute loopback callback, HTTPS, token refresh and HTTP 429 `Retry-After`. Tokens are stored in macOS Keychain / Windows Credential Manager / Linux Secret Service, never in settings JSON or IPC. Linux needs an unlocked Secret Service such as GNOME Keyring/KWallet. Disconnecting removes local credentials; revoke account-side access separately in Spotify if needed.

Spotify's playback Web API requires Premium and application access. Real account/network testing requires authorization. References: [PKCE](https://developer.spotify.com/documentation/web-api/tutorials/code-pkce-flow), [playback API](https://developer.spotify.com/documentation/web-api/reference/start-a-users-playback), [redirect URI rules](https://developer.spotify.com/documentation/web-api/concepts/redirect_uri).

## Browser extension and YouTube Music

- Chrome/Edge/Brave: [Chrome Web Store](https://chromewebstore.google.com/detail/ckiclljanaepofdchcdbpfcgdhcepocg?hl=en).
- From source: `npm run extension:build`, then `chrome://extensions` → Developer mode → Load unpacked → `dist-extensions/chromium`.
- Firefox: `about:debugging#/runtime/this-firefox` → Load Temporary Add-on → `dist-extensions/firefox/manifest.json`. Persistent distribution needs Mozilla signing.
- Enable and save **Browser bridge** in Deskody. Reveal the pairing key and copy it into the extension options.
- Refresh `music.youtube.com`, manually play once, then choose **Other players → YouTube Music** in Deskody.

In the rule editor, expand **Paste a link** or **Edit link** to enter a YouTube Music link. Supported examples include

```text
https://music.youtube.com/watch?v=LkoXilp7FPY&list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg
https://music.youtube.com/watch?v=LkoXilp7FPY
https://music.youtube.com/playlist?list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg
https://music.youtube.com/watch?v=LkoXilp7FPY&start_radio=1
```

Playlist, mix and radio ordering is determined by YouTube Music. Deskody uses the existing tab/PWA and its in-page navigation without bringing it forward or triggering “Leave app?” by replacing the page. Volume transitions and playback verification use the media element's elapsed time. On failure, volume is restored; an acknowledgement timeout does not automatically pause an already playing track. Explicit cancellation stops a pending operation.

A content command waits up to 16 seconds for acknowledgement. New playback/settings/quit commands cancel a pending transition; changing only the display language does not. New context scanning resumes after the transition. If autoplay is blocked, manually play once and retry. YouTube Music DOM changes may require updating playlist-page extraction; direct `watch` links avoid that step.

Deskody Bridge 0.1.8 delivers manual commands through a waiting local connection,
reducing the heartbeat delay for play/pause, skips and seeking. Update the extension
as well as the app to use it; YouTube Music buffering can still take time.

Bridge 0.1.9 keeps duration, position and seeking on YouTube Music's content timeline
and rejects mixed samples during track changes. Total-time labels follow YouTube
Music's own progress bar while seek limits keep the precise track length. Update/reload the extension and
refresh YouTube Music to apply this timing fix; pairing is retained.

Bridge 0.1.12 fixes saving to a playlist after an update: Chrome could keep running the previous
background script, even after a restart, and drop the list of playlists.

After updating extension files, click **Reload** in the browser extension manager and refresh the YTM tab/PWA. Pairing is retained. You do not need to change the macOS language or Apple Events JavaScript settings.

### Bridge privacy

The [privacy policy](PRIVACY.md) lists everything the extension and the app handle.

The extension uses `tabs`, `storage`, `alarms` and loopback access. From Bridge 0.1.22, it runs only on `music.youtube.com`; earlier versions, and the Firefox build, also run a small heartbeat script on other sites that reads no page content. Incognito tabs, URL queries/fragments and browsing history are not sent as detected context. User-provided playback links are separate commands with only necessary parameters (`v`, `list`, `start_radio`, `index`, `params`). System audio is not recorded.

The bridge listens only on `127.0.0.1:43827`. Requests are limited to 256 KiB; Host, Origin and constant-time Bearer authentication are checked. From Bridge 0.1.15, the extension sends the key and tab context only after the app has proved that it knows the key, so update the app before the extension. If the key may have leaked, choose **Show pairing key → Create a new key** and paste the new one into the extension. Context expires after eight seconds. Web pages receive no CORS access. The pairing key has user-only file permissions, which are not a substitute for OS isolation against malicious processes running as the same user.

## Packaging

Build on each target operating system:

```sh
# macOS: .app and .dmg
npm run bundle -- --bundles app,dmg

# Windows: NSIS .exe
npm run bundle -- --bundles nsis

# Linux: .deb and .AppImage
npm run bundle -- --bundles deb,appimage
```

Outputs are in `src-tauri/target/release/bundle/`. `CI=true` skips the DMG Finder-layout script for unattended macOS builds. Linux AppImage builds can use `APPIMAGE_EXTRACT_AND_RUN=1`. `.github/workflows/build.yml` tests, lints and packages on three native runners, uploading artifacts without publishing a release. See also [Windows build instructions](docs/WINDOWS-BUILD.md).

For Intel/universal macOS distribution, install the Rust targets and run `npm run bundle -- --target universal-apple-darwin --bundles app,dmg`. Local builds are ad-hoc signed, without Developer ID or notarization; set `APPLE_SIGNING_IDENTITY` to sign with your own Developer ID, and do not commit keys. Releases are prepared with `npm run release:macos -- build`, which signs with the Developer ID certificate in the keychain and has Apple notarize the result, and `npm run release:macos -- sign`; see [AGENTS.md](AGENTS.md). References: [macOS signing](https://v2.tauri.app/distribute/sign/macos/), [Windows signing](https://v2.tauri.app/distribute/sign/windows/).

## Architecture

```text
src/                         React UI and typed IPC client
  App.tsx                    Dashboard, rules, settings, activity
  TrayPanel.tsx              Windows/Linux quick controls
  i18n.ts                    Shared language store and presentation translation
  bridge.ts                  invoke + listen; isolated web preview
  settings.ts                Import and form validation
locales/en.json               Shared English catalogue (Turkish source keys)
src-tauri/src/
  model.rs                   IPC/data contracts, persisted language
  i18n.rs                    Native presentation translation
  platform/mod.rs            Platform trait and cfg selection
  platform/macos.rs          JXA player and browser adapter
  platform/windows.rs        Win32, UIAutomation, GSMTC, WASAPI
  platform/linux.rs          X11, compositor, MPRIS
  engine.rs                  Priority engine and monotonic debounce
  media.rs                   Playback ownership, manual override, fades
  runtime.rs                 Serial queue, snapshots, cancellation, retry delay
  config.rs                  Validation, atomic storage, playback URL validation
  browser.rs                 Paired loopback bridge and YTM adapter
  spotify.rs                 OAuth/PKCE, credential storage, Spotify Web API
  spotify_desktop.rs         macOS Spotify CLI playback and device selection
  desktop.rs                 Tauri commands, tray and window lifecycle
src-tauri/native/menu.m       macOS menu-bar panel
src-tauri/native/macos.m      Cocoa/AX/CoreAudio FFI
browser-extension/           Extension sources
scripts/package-extension.mjs Chromium and Firefox packaging
tests/                       Playwright flows and native integration tests
docs/ARCHITECTURE.md          Architecture decisions and operational limits
```

## Verification

```sh
npm run check
npm run test:rust
npx playwright install chromium
npm run test:e2e
cargo fmt --manifest-path src-tauri/Cargo.toml --check
cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets -- -D warnings

# macOS GUI session; uses temporary test windows, no user settings or music
python3 scripts/test-native-menu.py
python3 scripts/test-native-notch.py
```

Tests cover rule priority, deceptive domains, PDFs, debounce, volume restoration, manual pause, playlist resumption, PKCE, bridge authentication, rule editing/import, application selection, tray IPC, language persistence and switching without restarting playback. Native menu tests cover the current Space and another application's fullscreen Space.

Real accounts, macOS TCC permissions and physical Windows/Linux desktop sessions require acceptance testing on those systems. Cross-compilation does not verify runtime or installer behavior.

## Settings, privacy and compatibility

Settings use the OS application configuration directory under `dev.musicoptimizer.desktop`. `DESKODY_CONFIG_DIR` selects a separate directory for testing; legacy `MUSIC_OPTIMIZER_CONFIG_DIR` remains supported with lower precedence. OAuth credentials are stored separately in the OS credential store.

Writes use a temporary file, fsync and atomic replacement. Corrupt or unknown-version settings are not silently deleted: automation starts disabled with an error, and saving replaces the file. Up to 100 rules are accepted. Music played from the notch search and your favorites are stored in `music-library.json` beside the settings: title, artist, kind and link, without covers. The file is never sent anywhere. Only the latest 40 activity events are kept in memory; active window titles and sanitized URLs are not written to disk. When showing song search results, media controls or the compact notch, Deskody may request album artwork from allowlisted Spotify/YouTube artwork CDNs. Downloads have a size/time limit, follow no redirects and are cached only in memory. These requests expose the usual network metadata to the artwork provider; rules and active-app/browser context are not included. Optional Spotify Web API makes its own authenticated requests.

The app is **Deskody**, the extension **Deskody Bridge**, the macOS bundle `Deskody.app` and executable `deskody`. The displayed version comes directly from `package.json`. Legacy bundle identifiers, configuration paths, Spotify keyring service, Firefox extension ID and internal bridge events are intentionally retained so existing permissions, settings and pairing survive updates.
