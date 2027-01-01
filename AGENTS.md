# Deskody — agent guide

Read this file before changing the project. It applies to the whole repository.
Keep it concise and accurate so a new session can work without previous chat history.

## Start here

1. Read `git status --short`; preserve existing user changes.
2. Read this guide, then the relevant source files and tests from the map below.
3. Check [README.md](README.md) for current product behavior and setup. Read deeper docs only for the area being changed.
4. Implement the requested scope, run relevant checks, and update affected documentation before finishing.

Treat implementation and current tests as the source of truth. Older sections in
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and [docs/VALIDATION.md](docs/VALIDATION.md)
include historical behavior and test results; they are not proof of the current build.
[prompt.md](prompt.md) is the original brief, not a description of everything implemented.
If documentation conflicts with code, investigate and correct it rather than copying the discrepancy.

## Product and stack

- **Deskody**: local-first music automation based on the active app, document or browser tab. The extension is **Deskody Bridge**.
- macOS is the primary platform; Windows and Linux have separate native adapters. Do not assume macOS fixes apply to them.
- Tauri v2, Rust, React, TypeScript, Vite, Tailwind/CSS; Node.js 22+ and Rust 1.91+.
- A background worker owns automation. Closing the main window hides it; quitting shuts down the worker. Existing installations normally start in the tray.
- Main UI: English by default, Turkish selectable and persisted. README defaults to English with a Turkish link.
- Prefer Turkish when communicating with this project's owner, unless requested otherwise. Keep code identifiers and this contributor guide in English.

## Source map

| Area | Entry points and responsibilities |
| --- | --- |
| React entry | [src/main.tsx](src/main.tsx): main app or `?panel=tray` |
| Main interface | [src/App.tsx](src/App.tsx): window, top bar, unsaved changes; pages [Dial.tsx](src/Dial.tsx) (Now), [RulesPage.tsx](src/RulesPage.tsx), [HistoryPage.tsx](src/HistoryPage.tsx), [SettingsPage.tsx](src/SettingsPage.tsx); [RuleEditor.tsx](src/RuleEditor.tsx); [Transport.tsx](src/Transport.tsx): the dial's media buttons and playlists |
| Dial and rule pictures | [src/dialMath.ts](src/dialMath.ts): station angles, ring, rule order; [src/ruleText.ts](src/ruleText.ts): a rule as a sentence; [src/RuleArt.tsx](src/RuleArt.tsx): application icons and covers; native icons in `applications.rs` (`mo_app_icon`); [src-tauri/src/covers.rs](src-tauri/src/covers.rs): covers of rule music on disk |
| First-installation introduction | [src/Onboarding.tsx](src/Onboarding.tsx): steps; [src/OnboardingPermissions.tsx](src/OnboardingPermissions.tsx): macOS permissions, one at a time; [src/OnboardingStage.tsx](src/OnboardingStage.tsx): example desktop; [src/firstRule.ts](src/firstRule.ts): first rule and playback detection; [src/onboarding.css](src/onboarding.css) |
| Application picker | [src/ApplicationPicker.tsx](src/ApplicationPicker.tsx); native discovery in [src-tauri/src/applications.rs](src-tauri/src/applications.rs) |
| Music picker | [src/TrackPicker.tsx](src/TrackPicker.tsx), [src-tauri/src/search.rs](src-tauri/src/search.rs) and the Spotify adapters |
| Notch music lists and pinning | [src-tauri/src/library.rs](src-tauri/src/library.rs): recent music and favourites; [src-tauri/src/keep.rs](src-tauri/src/keep.rs): turns the current music into the application's rule |
| Windows/Linux quick panel | [src/TrayPanel.tsx](src/TrayPanel.tsx), [src/tray.css](src/tray.css) |
| Shared media UI | [src/usePlayback.ts](src/usePlayback.ts): clock and seeking for the dial and the quick panel; [src/MediaControls.tsx](src/MediaControls.tsx), [src/media.css](src/media.css): the quick panel's player |
| Artwork | [src-tauri/src/artwork.rs](src-tauri/src/artwork.rs): bounded CDN allowlist/cache; Windows thumbnails are local data URIs |
| Main styling/assets | [src/style.css](src/style.css), [assets/icon.svg](assets/icon.svg), `src-tauri/icons/` |
| Frontend IPC/types | [src/bridge.ts](src/bridge.ts), [src/types.ts](src/types.ts) |
| Rule forms/import/defaults | [src/settings.ts](src/settings.ts); backend equivalents in model/config below |
| Localization | [locales/en.json](locales/en.json), [src/i18n.ts](src/i18n.ts), [src-tauri/src/i18n.rs](src-tauri/src/i18n.rs) |
| Desktop lifecycle/IPC/tray | [src-tauri/src/desktop.rs](src-tauri/src/desktop.rs) |
| macOS notch | [src-tauri/native/notch.m](src-tauri/native/notch.m), [notch.h](src-tauri/native/notch.h): hover NSPanel, geometry, animations, mouse hit testing; [notch_audio.m](src-tauri/native/notch_audio.m): optional process tap and seven-band meter; [notch_search.m](src-tauri/native/notch_search.m): search field and results; [notch_rules.m](src-tauri/native/notch_rules.m): flow control and rule switches; [notch_drawer.m](src-tauri/native/notch_drawer.m): up next and lyrics below the player; [docs/NOTCH.md](docs/NOTCH.md) |
| In-app updates (macOS) | [src-tauri/src/updates.rs](src-tauri/src/updates.rs): state, updater plugin, restart; [src/UpdateBanner.tsx](src/UpdateBanner.tsx); settings in `plugins.updater` of `tauri.conf.json` |
| Start at login (macOS 13+) | [src-tauri/src/login.rs](src-tauri/src/login.rs), `mo_login_start` in `macos.m`; [src/LoginStartRow.tsx](src/LoginStartRow.tsx): switch in settings and the introduction |
| macOS menu-bar panel | [src-tauri/native/menu.m](src-tauri/native/menu.m), [menu.h](src-tauri/native/menu.h): content, commands and state; [status_panel.m](src-tauri/native/status_panel.m): window, status item, opening and closing |
| Shared by both native surfaces | [notch_shared.m](src-tauri/native/notch_shared.m): colours, covers, keyboard panel; the search, drawer and suggestion views of the notch; [rules.h](src-tauri/native/rules.h): rule order and names |
| Runtime coordination | [src-tauri/src/runtime.rs](src-tauri/src/runtime.rs): `Service`, serial command queue, snapshots, cancellation, quick changes |
| Shared Rust contracts | [src-tauri/src/model.rs](src-tauri/src/model.rs): `Settings`, `Rule`, `Matcher`, `Action`, `Status`, `Language` |
| Rule decisions | [src-tauri/src/engine.rs](src-tauri/src/engine.rs): pure evaluation, priorities, `Gate` debounce |
| Media transitions | [src-tauri/src/media.rs](src-tauri/src/media.rs): controller ownership, manual override, fades/restoration |
| Config/validation | [src-tauri/src/config.rs](src-tauri/src/config.rs): atomic storage and music target validation |
| OS abstraction | [src-tauri/src/platform/mod.rs](src-tauri/src/platform/mod.rs): `Platform` trait, target selection via `cfg` |
| OS implementations | [macos.rs](src-tauri/src/platform/macos.rs), [windows.rs](src-tauri/src/platform/windows.rs), [linux.rs](src-tauri/src/platform/linux.rs) |
| macOS FFI/processes | [src-tauri/native/macos.m](src-tauri/native/macos.m), [src-tauri/src/process.rs](src-tauri/src/process.rs), [src-tauri/build.rs](src-tauri/build.rs) |
| Spotify macOS content playback | [src-tauri/src/spotify_desktop.rs](src-tauri/src/spotify_desktop.rs), [src-tauri/native/spotify.m](src-tauri/native/spotify.m) |
| Optional Spotify Web API | [src-tauri/src/spotify.rs](src-tauri/src/spotify.rs): OAuth/PKCE, devices, credential storage |
| Browser bridge | [src-tauri/src/browser.rs](src-tauri/src/browser.rs): authenticated loopback service and remote media adapter |
| Extension | [browser-extension/background.js](browser-extension/background.js): MV3 coordination; [music.js](browser-extension/music.js): isolated content bridge; [music-page.js](browser-extension/music-page.js): YTM page adapter |
| Extension targets/options | [media-target.js](browser-extension/media-target.js): URL validation; [options.js](browser-extension/options.js) and [options.html](browser-extension/options.html): pairing UI; [manifest.json](browser-extension/manifest.json): permissions/version; [_locales](browser-extension/_locales): its texts in both languages |
| Privacy and store texts | [PRIVACY.md](PRIVACY.md), [PRIVACY.tr.md](PRIVACY.tr.md); [docs/web-store/LISTING.md](docs/web-store/LISTING.md): Chrome Web Store texts, answers and pictures |
| Tauri security/bundles | [src-tauri/tauri.conf.json](src-tauri/tauri.conf.json), [src-tauri/capabilities/main.json](src-tauri/capabilities/main.json), [title-bar.json](src-tauri/capabilities/title-bar.json) (dragging by the top bar on macOS), [Info.plist](src-tauri/Info.plist), [Entitlements.plist](src-tauri/Entitlements.plist) |
| Build/release helpers | [scripts/run.mjs](scripts/run.mjs), [scripts/release-macos.mjs](scripts/release-macos.mjs), [scripts/package-extension.mjs](scripts/package-extension.mjs), [scripts/package-windows-test.py](scripts/package-windows-test.py) |
| CI | [.github/workflows/build.yml](.github/workflows/build.yml): native macOS/Windows/Linux checks and installer artifacts; does not publish releases |

`src-tauri/native/panel.m` and its test helper describe an earlier macOS NSPanel approach.
The current production macOS quick controls use **NSStatusItem → `DeskodyStatusPanel`**, not that panel, an NSMenu or a React webview.

## Data flow and contracts to preserve

`React → bridge.ts invoke → desktop.rs → Service command queue → runtime worker → engine/media → Platform or browser bridge`.
The worker publishes `Snapshot { settings, status, permissions, players }` through `deskody://status`.
The native macOS panel invokes the same service and receives a private JSON snapshot with translations.

- Keep Rust serde contracts, TypeScript types, IPC callers and fixtures aligned. Register new commands in `desktop.rs`; do not grant broad shell/filesystem capabilities to the frontend.
- `search_tracks` and the notch's `search` action are a read-only exception to the command queue. Both use `search_catalogue` and offer the same kinds (`search::Kind`): `all` by default, or songs, videos, albums or playlists. Spotify has no videos. Keep the service's own ranking in `all` and omit results without a playback target (artists, profiles, podcasts). The notch uses the committed player's source. Check the requested source against committed settings, run bounded searches off the worker, discard stale UI results and never start playback. macOS uses the running Spotify CLI, Web API mode uses the existing OAuth connection, and YouTube Music uses its unofficial public catalogue without browser cookies; albums play through their `OLAK5uy_` playlist. Stream validated search covers separately via the per-request `covers` IPC channel, keyed by track URL. Keep them out of settings and the playback artwork queue. Only the validated `playlist` target drives playback. Optional `Action::Play.trackLabel` is display data cleared on manual link edits.
- The serial worker owns native handles and media decisions. Avoid blocking OS/network work in React or on the AppKit main thread; AppKit UI work belongs on the main thread. Native deployment-version guards use `NSProcessInfo`; Clang `@available` can introduce runtime helpers missing from the final Rust link.
- Quick changes operate on **current committed settings**, not an old full snapshot. Publish committed state before acknowledging a successful save. Preserve unrelated dirty forms in the main window.
- Settings writes are validated and atomic. Do not silently replace corrupt configs or erase users' rules to fix a migration.
- `Settings.notchEnabled`, `notchNowPlaying` and `notchFullscreen` default to true for new settings and missing fields (a stored false stays); `notchLiveAudio` defaults to false, `notchBrowser` to null. All notch quick changes are presentation-only like language. Use `FullScreenNone` to exclude fullscreen Spaces, recreating only the panel when eligibility changes (WindowServer retains old eligibility on an existing panel); pause interaction and observation while off the active Space. Space changes preserve the stationary panel, expansion and hover suppression without reordering in either fullscreen preference mode. With fullscreen on, dynamically resolved SkyLight functions attach only the notch panel to an app-owned overlay Space for physical swipes, with AppKit collection behavior as fallback. Release the overlay when the panel is hidden or recreated. Whenever the panel joins an overlay, remove its other Space memberships: WindowServer adds it to every desktop Space at startup and after an overlay is destroyed, which makes it slide with swipes. The panel must reach the physical screen top, and hover includes that edge without accepting pointers above its screen. On physical-notch displays, the collapsed fill and stroke end at the camera safe-area pixel edge and cast no shadow. Explicit collapse suppresses hover until the pointer leaves. Hiding collapsed metadata preserves hover, uses physical notch width and stops compact observation/decoration animation. Decorative views must pass hit tests through even during crossfades. The native notch is macOS-only and must never activate the app. Its panel accepts the keyboard only while the user has search open, and releases it with `resignKeyWindow` on every way out (never by ordering the panel out). Keep mouse-only monitoring and click-through outside its visible shape, stop monitors/timers when disabled/suspended, and respect Reduce Motion. Compact `observeCompact` uses a slower media lease; it must not restart automation.
- Live notch bars use a private unmuted macOS 14.2+ process tap only during visible compact playback with motion enabled. Require the committed local player or a connected YTM Bridge with an explicitly selected browser. Never fall back to system-wide or microphone input. Scale each bar relative to its band's recent average, not with a fixed loudness curve, which pins all bars high in dense music. Keep sample data within the native analyzer, and HAL setup/teardown off AppKit and the automation worker. Decode the notch thumbnail and sample its tint off the main thread. Hold the cover in either notch view and its compact tint through brief artwork gaps with a shared deadline. Crossfade the visible artwork when the current cover arrives, synchronize the compact tint, and honor Reduce Motion.
- `Settings.onboardingDone` is false only on a first installation: `Store::start` requires both `settings.json` and `browser-token` to be absent, then records the state at once so quitting halfway resumes. A missing legacy field or a failed settings load means done, so updates never show the introduction. Finishing or skipping sends `QuickChange::OnboardingDone` (presentation-only); nothing sets it back to false. The first rule switches the bundled example rules off and turns automation on; skipping changes neither.
- While the introduction is open on macOS, nothing in the background may trigger a permission prompt: `players` and browser tab reads skip applications whose Automation consent is not already granted. Only its buttons call `request_permission` (`spotify`, `browser`, `accessibility`, `audio`). `Permissions.grants` carries the states and is empty once the introduction ends. `AEDeterminePermissionToAutomateTarget` can block forever, for example when the target is closed: call it only on a background thread and only for running applications. System audio has no public permission query, so `macos.m` uses the private TCC symbols and falls back to "granted" (macOS then asks at first use) when they are missing. Granting audio there also enables `notchLiveAudio`.
- `Settings.language` is `en | tr`; absent legacy fields default to `en`. Language changes use `QuickChange::Language`, preserving cancellation generation, playback ownership and gate state.
- Turkish source strings are catalogue keys in `locales/en.json`; English values are shared by React and native presentation. Add both language paths for new UI/errors. Do not translate rule names, app identifiers/names, URLs or track metadata. Use structured playback activity for translating system reasons/actions separately from user data.
- Interface text states what something is or does, briefly. No slogans, taglines or decorative labels; page titles are the navigation names. The notch and the menu-bar panel show title and artist without the player's name, and no surface names the technical route (extension, native).

## Behavior that must not regress

- Automatic music changes and quick controls must not activate Spotify, YouTube Music or Deskody, or move the user to another Space. Only an explicit open-main action should bring up the main window.
- macOS quick controls use system appearance, SF Symbols and native switches, including fullscreen Spaces. Changing React tray styles alone does not change this panel. Tauri's `~2.12` constraint relates to its native tray access; review that integration before upgrading.
- `Player` timeline fields are exact seconds with Unix `sampledAt`; optional `displayDuration` is a provider total-time label only (bounded to three seconds from actual duration), never a seek bound. Prefer it for total labels, otherwise round up; elapsed labels round down and seek limits retain fractional duration; `TransportRequest` includes player ID and seek track ID. Revalidate against fresh selected-player metadata before execution. Normalize invalid/live duration; respect capability flags. Skip/seek must preserve rule ownership, paused seeking and focus. See [docs/MEDIA-CONTROLS.md](docs/MEDIA-CONTROLS.md).
- `observe_media`/native `observe` grant a short visible-controls polling lease; do not reset the gate or restart playlists. Artwork network I/O runs off the automation worker and AppKit thread; accept only bounded raster images from allowlisted CDNs, never arbitrary page URLs.
- Control only the selected player. Never substitute an ambiguous global play/pause toggle for an autonomous pause. Disabling automation leaves current music playing.
- Detected media and call audio interrupt before user rules when automation and `pauseOnOtherAudio` are enabled. Audio signals from native apps, the browser, and macOS call processes must stay distinct so YouTube Music cannot interrupt itself or hide a native call. URL alone is not an interruption. Automatic return requires the same confirmed paused player and track, and applies only within the rule that was in effect; entering another play rule starts that rule's own music. User pause rules still outrank play rules, then priority and rule ID decide.
- `pauseOnLock` (off by default, macOS) pauses once per lock as a media interruption, so unlocking continues the same track. `ScreenLock` in `runtime.rs` leaves music alone that the user starts while locked, for example with a media key or on a phone; never pause it again. "Continue anyway" during a call does not cover a later lock. The lock screen (`com.apple.loginwindow`) is never a work context: it keeps the previous one, so a manual pause also survives a lock.
- macOS owns the start-at-login state (`SMAppService`); do not copy it into `Settings`. Never register without the user's click, and refuse an application running from a disk image. Its calls talk to a system service: keep them off the main thread. Starting at login must not open the window.
- Multiple applications in one rule use OR matching. Switching between those apps or resuming the same playlist after an interruption must not restart unchanged content. Re-entering a rule for a single song starts it again only if the player moved to another track; refreshes and polls never do.
- App activation (macOS `mo_observe_activation`) only wakes the worker through `Command::ContextChanged`; it must not reset the gate or skip `settleMs`. The worker also wakes when the settle delay ends. The ten-second retry delay applies only to the decision that failed.
- Music picked in the notch search (`Service::play_target`, `Controller::choose_music`) holds for the current or pending work rule, also through pause/resume and gate resets. A different settled play rule or returning to automation ends that. User pause rules still win.
- `Service::queue` and `Service::like` must not touch playback, the rule in effect or the manual choice. Confirm the result with the player: Spotify's CLI reports success even when it queued nothing. A like carries the track ID it was meant for. Leave `Player.liked` absent when the player cannot tell; never report an unknown state as false.
- `Service::edit_queue` changes one song of up next: move, remove or jump. Name songs by `SavedMusic.entry`, never by position or link: the queue moves on meanwhile and can hold a song twice. Moving and removing never touch playback or the rule; a jump counts as a skip. Read every change back. The extension sends `entry` only when `upcoming` asks for it (`entries`), because older apps reject unknown fields.
- `Service::suggestions` only reads. The notch asks while it is closed, renews now and then and never replaces covers on screen; failures stay silent. Only its refresh button (`more`) replaces them at once and shows a failure. Suggestions must not change the notch's size.
- A page command with an answer has to be listed in `music-page.js`, `music.js` (allowed, and slow if it asks a server), `background.js` (`asked`) and `CommandResult`. Cover it in `background.test.js` and `extension.spec.ts`; a missing entry loses the answer without an error.
- `spotify_cli` leaves commands unanswered when three or more run at once. Run at most two (`Content::read_all`).
- `Service::upcoming` and `Service::lyrics` only read, from the player on screen. Lyrics come from YouTube Music's own page and from nowhere else; show them, never store or log them, and use invented text in tests and captures.
- `Service::save_to_playlist` saves the track captured when the user opened the playlist choice, even if another one plays by then. Offer only playlists the user can add to, refuse duplicates, and never read YouTube cookies or tokens: the extension uses the page's own `networkManager`. `commandResult` is sent only for a command that asked for it, because older apps reject unknown fields.
- Repeat and shuffle are `TransportAction`s with an explicit target state. Offer only what the player reports: the Spotify app cannot tell one-song repeat from off, so `can_repeat_one` stays false there.
- `Service::collection` reads the library (playlists and albums) of the selected player for the notch. It is read-only, is never stored and shares the search view, the cover downloads (`send_covers`) and the item checks (`SavedMusic::checked`). `library.rs` is something else: recent and favourite music.
- The notch's ten-second skips use the ordinary seek with its track ID. Presses during a running seek move the shown position and end in one more seek.
- The menu-bar panel offers what the notch does, through the same views. A change to one of those views has to work on both: use `dnInk` and `dnLayerInk` instead of fixed white (the panel can be light), and take widths from the view's bounds. Live audio bars and the compact form belong to the notch.
- Both surfaces number their own questions. Answers and results go only to the one that asked (`Surface` in `desktop.rs`), and each has its own cover downloads.
- The panel must never activate Deskody. It takes the keyboard while open and closes on Escape, a click elsewhere, another application or another Space, but not during a drag or an open context menu (`holding`). Its view on the status button has to stay above the tray library's own, which would open the fallback menu.
- Pages of the menu-bar panel turn with one animation (`step` in `menu.m`). Place what lies in or below a page through `layoutContent`, never by itself, and keep the height while a page is `loading`.
- A notch page (rules, library, search) closes with the header button that opened it; keep two buttons on each side of the camera. The rules page sends the panel's `enabled` and `rule` quick changes. It never takes the keyboard and closes when the pointer leaves. Switches move at once; ones flipped during a running command follow it one by one, and an error returns them all to the committed settings.
- `keep.rs` writes ordinary rules through the normal validated save. Never let the pin override a pause rule or a more specific rule. Undo only while the saved settings are still the ones it wrote.
- `covers/` holds the covers of rule music, named by the SHA-256 of its link, at most 256 KB each; `save_settings` and the start remove those no rule uses. A cover comes from the search result that was chosen, or from the player only while `Keep.kept` says that exactly the rule's music plays. Never put covers in settings or exported rules, and never fetch one just for the window.
- The main window has no panels, outlines or badges: sage is for what plays, what is on and the one main action. In the dial nothing moves unless something changed, a click on a station shows its rule but starts nothing, and with more than nine rules the dial turns under the needle. `tray.css` keeps the quick panel's own controls; `style.css` is shared, so compare that panel after changing it. Class names are global: check the introduction's stage too.
- A seek from the dial must not set the window's `busy`: that locked the ring and dropped the next drag. `transport` in `App.tsx` runs one seek at a time and keeps only the newest waiting one; `usePlayback` holds the new position until the answer. A drag past an end of the ring stays at that end (`follow` in `dialMath.ts`). The cover takes no pointer events: WebKit, unlike Chromium, also hits the cut-off corners of a picture in a round box, and those lie over the ring.
- The dial's row offers the notch's playback buttons. One the player cannot answer (`liked`, `shuffle`, `repeat`, `canSave`) is left out, and its counterpart keeps an empty place so that play stays under the cover.
- On macOS the page draws under a transparent title bar. Only elements with `data-tauri-drag-region` move the window, so give it to new bare areas of the top bar, never to controls.
- `music-library.json` holds only kind, title, artist and link; no queries, covers or context. An unreadable file is set aside as `music-library.broken.json`, not overwritten.
- Bind manual pause to the current or pending work rule, including an unmatched context. Keep it through transient context changes, media interruptions and reevaluation of the same rule. A different settled work rule or explicit resume releases it. Restore player volume on transition error/cancellation; never manipulate system master volume as a fade fallback.
- Run `spotify_cli` only after `moSignedBySpotify` accepts its Developer ID signature: child processes use Deskody's macOS permissions, and any application can claim Spotify's bundle identifier.
- macOS Spotify content starts through the running Spotify app's bundled `spotify_cli` only when the Mac is already the active Connect device or no device is active (Spotify reports this as a missing, null or empty `active_device_id`). `--device` names this Mac only in the idle case with other devices listed; it must never take playback from an active device. Metadata, pause/resume/volume and previous/next/seek use JXA. No Premium, extension or Web API is required for this local route. Do not reintroduce automatic Connect transfer, AppleScript `play track`, URL-opening or focus-stealing fallback behavior. See [docs/SPOTIFY.md](docs/SPOTIFY.md).
- Windows GSMTC controls the existing Spotify session but cannot select tracks/playlists: that feature currently requires Web API. Linux depends on MPRIS capabilities. Do not claim macOS parity without implementation and platform evidence.
- YouTube Music uses the paired extension and in-page SPA navigation. Do not restore `tabs.update({url})`, full-page navigation or window/tab activation: they caused the leave-app prompt and focus loss.
- Rich extension metadata is negotiated with `x-deskody-media-version`; the authenticated 20-second `/commands` long-poll is negotiated with `x-deskody-command-version`. Deduplicate commands across long-poll/POST delivery, capture acknowledgement/error generation before awaiting a media read, immediately report post-command state, and keep legacy polling working. Interactive `Platform::selected_player` avoids unrelated native discovery for paired YTM commands; publish post-command selected-player state before replying. Seeking previews the captured track/duration and holds its position against stale snapshots for at most three seconds; the notch sends one seek on release.
- YTM content duration/current time and seeks must share the loaded player's timeline (`getDuration`/`getCurrentTime`/`seekTo`), never mix it with raw stream offsets. Gate timeline/seek on loaded/response identity and content-length agreement; a loading API must not reuse the previous stream's time. Scoped media fallback is only for an absent API pair. `npm run check` includes extension JS regressions alongside frontend tests.
- YTM success requires actual playback progress, not just a matching URL or `play()` call. Preserve bounded acknowledgement, cancellation and volume/mute recovery. Do not automatically pause already-playing music merely because an acknowledgement timed out.
- Unsupported OS/permission/player capabilities must remain explicit. Generic GNOME/KDE Wayland app detection is not implemented; Sway/Hyprland and X11 have adapters.

## Configuration, privacy and compatibility

- Preserve the legacy bundle/config identity **`dev.musicoptimizer.desktop`**, keyring service, Firefox extension identity and internal page events. Branding is Deskody; renaming these storage/OS identities can lose permissions, pairing or settings.
- `DESKODY_CONFIG_DIR` overrides the app config directory; legacy `MUSIC_OPTIMIZER_CONFIG_DIR` is the fallback. Use an isolated directory for tests. OAuth credentials remain in the OS credential store independently of this override.
- The Chromium extension runs only on `music.youtube.com`. Do not add a script for other sites: `report()` calls the tabs API every 1.5 seconds, which keeps the worker running. Measure this without a debugger, because an attached one (Playwright) keeps the worker alive by itself. Firefox was not measured, so its package keeps `heartbeat.js`.
- When the extension or the app starts to handle, store or send something new, update both privacy policies, the list on the extension's settings page and `docs/web-store/LISTING.md` in the same change. The settings page must name the data above the button that agrees to it.
- The extension sends the pairing key and tab context only after `/hello` proves that the app knows the key (HMAC over a fresh nonce, before every request). Never fall back to sending them unverified, not even for older apps. Keep `storage.local` closed to content scripts. `renew_pairing_token` replaces the key and refuses the old one at once.
- Browser bridge: `127.0.0.1:43827`, paired Bearer authentication, Host/Origin validation, bounded requests and expiring context. Spotify OAuth callback: `http://127.0.0.1:43828/callback`.
- `Cargo.toml` sets minimum versions of `webpki-roots` and `rustls-webpki` because older ones trust certificates with public private keys. HTTPS uses this bundled list, not the system's, so check advisories before a release.
- Updates install only on the user's request and only when signed with the private key of `plugins.updater.pubkey`. Keep `requireSignedVersion`: `latest.json` itself is unsigned, so without it an old release could be offered as a new one. Never replace the public key: installed versions accept no other. The private key and its password stay with the owner, never in the repository, CI or a chat.
- Never commit or print real pairing keys, OAuth tokens, account responses or personal settings. Browser context URL sanitization is separate from explicit user-provided playback targets.
- `npm run dev` is a UI preview: no real OS/media control. Its settings live in `deskody-preview-v1` localStorage, with legacy key compatibility; they are not desktop settings.
- `.tools/`, `node_modules/`, `dist/`, `dist-extensions/`, `dist-releases/`, `src-tauri/target/` and test outputs are ignored/generated. Do not depend on a developer's `.tools/` contents being present in a clean clone.

## Commands and verification

Run from the repository root. `scripts/run.mjs` locates Rust, optionally uses the project Cargo cache and configures macOS Command Line Tools. Prefer it when `cargo` is not on PATH.

```sh
npm ci
npm run desktop                         # Real Tauri app
npm run dev                             # Browser-only preview, port 1420
npm run check                           # TypeScript/Vite + Vitest
npm run test:rust                       # Core Rust tests, no desktop feature
node scripts/run.mjs cargo fmt --manifest-path src-tauri/Cargo.toml --check
node scripts/run.mjs cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets -- -D warnings
npx playwright install chromium
npm run test:e2e
npm run extension:build
```

Use `CARGO_NET_OFFLINE=true` only when dependencies are already cached. If browser binaries are in `.tools/playwright`, set `PLAYWRIGHT_BROWSERS_PATH="$PWD/.tools/playwright"` consistently for installation and testing. The extension test needs full Chromium, not only the headless shell.

| Changed area | Relevant checks |
| --- | --- |
| UI/rule editor/application picker | `npm run check`; `tests/app.spec.ts` |
| Dial, rules, history | `src/dialMath.test.ts`, `tests/dial.spec.ts` (every state, window sizes, reduced motion; writes screenshots to `test-results/`); Rust `covers` and `applications` tests |
| First-installation introduction | `tests/onboarding.spec.ts` (writes screenshots to `test-results/`), `src/firstRule.test.ts`; Rust config tests |
| Localization/persistence | `src/i18n.test.ts`, `tests/language.spec.ts`; Rust config/runtime tests |
| macOS notch | `python3 scripts/test-native-notch.py` (`--drawer` alone needs neither the pointer nor the screen); menu-bar panel test; settings persistence/runtime tests; `tests/language.spec.ts` |
| Quick controls/IPC | `tests/tray.spec.ts`; Rust runtime tests; on macOS `python3 scripts/test-native-menu.py` (`--content` alone shows only a status icon) |
| Rules/fades/URL validation | `npm run test:rust`; shared corpora in `tests/fixtures/`; frontend validation tests |
| Media controls | `src/MediaControls.test.ts`, `tests/tray.spec.ts`, `tests/dial.spec.ts`, `tests/extension.spec.ts`; Rust transport/artwork tests; menu-bar panel test |
| Start at login, pause on lock | `tests/login.spec.ts`; Rust `login`, `engine` and `runtime` tests. Registering a build changes the user's login items: ask first. |
| In-app updates | `tests/update.spec.ts`; Rust `updates` tests; menu-bar panel test. Before a release that changes them, update a test build with its own identifier, key and local server. |
| Browser extension/YTM | `npm run extension:build`; `tests/extension.spec.ts`; real account/PWA acceptance when applicable |
| Music search | Rust search/config tests, `tests/app.spec.ts`; the notch suite for its search. Optional read-only live checks via `npm run test:rust -- search::tests::live_ -- --ignored` need network access and a signed-in running Spotify on macOS. |
| Notch queue, up next, lyrics, likes, playlists, library, skips, lists and pin | Rust tests (`library`, `keep`, `runtime`, `spotify_desktop`), `browser-extension/music-page.test.js`, the notch suite. The notch suite needs an unlocked screen: a locked Mac gives no window the keyboard. Do not run queue, library or playlist-changing commands against someone's real account without asking. |
| macOS Spotify | Rust Spotify tests; `python3 scripts/test-native-spotify.py` |
| OS adapters/build config | Full desktop Clippy/build for affected OS; cross-checks are useful but do not prove runtime behavior. A macOS build does not compile `platform/windows.rs` or `platform/linux.rs`: after changing `Player` or `Platform`, run Clippy with `--target` for both (see [docs/WINDOWS-BUILD.md](docs/WINDOWS-BUILD.md) for the Windows environment). |

Playwright starts Vite automatically. A focused run is `npm run test:e2e -- tests/language.spec.ts`.
Native panel/notch tests need a logged-in macOS GUI session and briefly create fullscreen fixtures; run them sequentially.
The Spotify test's optional `--live` mode changes real playback; use it only within the user's authorized scope and report its limits.
For documentation-only changes, check referenced paths/commands and `git diff --check`; do not rebuild or reinstall the app unnecessarily.

## Packaging and versions

```sh
npm run bundle -- --bundles app,dmg       # macOS
npm run bundle -- --bundles nsis          # Windows
npm run bundle -- --bundles deb,appimage  # Linux
python3 scripts/package-windows-test.py  # Built x64 installer + clean extension ZIP
```

- Default output: `src-tauri/target/release/bundle/`; explicit Rust targets add a target-name directory. Tester ZIPs go to `dist-releases/`.
- macOS unattended builds can use `CI=true` to skip the DMG Finder-layout script.
- See [docs/WINDOWS-BUILD.md](docs/WINDOWS-BUILD.md) for native Windows and macOS MinGW cross-build instructions. Pass `--installer` explicitly if multiple versions exist, and `--target` when not MSVC. Local `.tools/cross` sysroots are machine-specific, not a project prerequisite.
- Read the current app version from `package.json`. When releasing, keep it aligned with the root package entries in `package-lock.json`, the Deskody package in `src-tauri/Cargo.toml` / `src-tauri/Cargo.lock`, and `src-tauri/tauri.conf.json`. UI version labels derive from `package.json`.
- Extension version is independent in `browser-extension/manifest.json`. Change it when shipping extension changes, together with the `?v=` of `background.service_worker`: Chrome keeps running the old background script when files are replaced at an unchanged address, even after a restart, while content scripts are new; regenerate extension output instead of editing generated manifests.
- `npm run extension:store` also writes `dist-extensions/Deskody-Bridge-<version>-Web-Store.zip`. The Chrome Web Store needs this one, with the manifest at the top and no `?v=`; the release ZIP is for loading by hand.
- The app and the READMEs link to the extension's Chrome Web Store page, in the app's language (`browser::store_url`). Versions up to 0.1.25 link to the ZIP of their own release, so keep those assets. The store gives the extension another ID than a folder loaded by hand; only one may be active.
- `npm run release:macos -- build` writes a macOS release to `dist-releases/<version>`; it needs the Intel Rust target. If only its standard library was unpacked elsewhere, point `CARGO_TARGET_X86_64_APPLE_DARWIN_RUSTFLAGS="--sysroot <path>"` at it. `npm run release:macos -- sign` then asks for the key's password, checks the signature against the application's public key and writes `latest.json`. Publish the DMG, the extension ZIP, `Deskody_macOS_universal.app.tar.gz` and `latest.json` together: without the last two, installed versions find no update.
- `build` signs with the "Developer ID Application" certificate in the keychain, has Apple check the DMG through the `notarytool` profile `deskody`, staples the tickets to the DMG and the app and repeats Gatekeeper's check. `npm run release:macos -- notarize` repeats only Apple's part. The certificate, its private key and the app-specific password stay in the owner's keychain, never in the repository, CI or a chat; the owner enters them. `--ad-hoc` tries the script without Apple: never publish those files.
- Other local macOS bundles (`npm run bundle`) and CI bundles stay ad-hoc signed, not Developer ID notarized. Changing between the two signatures makes macOS ask for Accessibility and Automation again. Building a DMG does not prove that another Mac will accept it. Likewise, successful cross-compilation is not a Windows install/runtime test.
- When an installation update is part of the task, preserve user settings/pairing, back up the previous app and verify the installed version. Do not assume an ignored installer helper exists on another machine.

## Keep this guide current — required maintenance

Before finishing an implementation, review whether it changes this guide. Update it in the **same change** when files move, IPC/schema changes, commands/dependencies change, architecture or platform support changes, or a regression establishes a new invariant. No need to edit it for an unrelated cosmetic change.

- Replace obsolete statements in place; keep one concise description of the current design. Put detailed rationale in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), Spotify research in [docs/SPOTIFY.md](docs/SPOTIFY.md), and dated test evidence/limitations in [docs/VALIDATION.md](docs/VALIDATION.md).
- Update [README.md](README.md) and [README.tr.md](README.tr.md) together when user-facing instructions or behavior change; preserve their language-switch links.
- Avoid duplicating volatile version numbers, test counts, artifact hashes or machine paths here; link to their authoritative files instead. Historical test evidence must remain dated and must not be presented as a new test run.
- If genuinely unfinished work must be handed off, record a short, explicit note with affected files, evidence, blocker and next action; remove it once resolved. Never store credentials or private user data in handoff notes.
- Keep [CLAUDE.md](CLAUDE.md) as a pointer to this file rather than maintaining a second, drifting copy of the guide.

This is a repository instruction maintained during work, not a background synchronization service. Future agents must verify it against the current checkout and update it when their work changes these facts.
