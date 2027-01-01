# The main window as a dial — 2027-01-01

- The main window is new: a dial with the rules' applications around the music, rules as sentences, a history
  and settings in sections, in the same greens. The icon is new too. The notch and the macOS menu-bar panel
  were not changed.
- The owner tried it: dragging the window and the application icons work, seeking on the ring did not feel
  right. A seek no longer locks the ring, a drag past its end no longer jumps to the other end, the band to
  take hold of is twice as wide and the time stands beside the pointer. The owner then found places where a click
  did nothing: in macOS WebKit the corners of the square cover lay over the ring (350 of 906 measured points).
  After the cover stopped taking clicks, none did.
- The dial got the notch's playback buttons: like, shuffle, ten seconds back and forward, repeat and saving to
  a playlist. Automated tests used a stand-in for the application;
  the owner then tried the ring and the buttons with YouTube Music and confirmed that they work.
- Vitest (93), Playwright (67), Rust (142), Clippy for macOS and rustfmt passed. The built pages were also
  drawn in macOS WebKit with the application's security rules at 1100×780 and 760×600 and looked at.
- A Developer ID build for this Mac (Apple silicon, not notarized, still numbered 0.1.26) was opened with
  separate settings: the window buttons line up with the navigation. macOS does not draw a window on another
  desktop, the published 0.1.26 included, so the page inside the real window was not seen there.
- Still open when this was written: covers of rules in the installed application, VoiceOver, processor use with the window in view, an Intel Mac, and the new
  window on Windows and Linux.

---

# Deskody Bridge from the Chrome Web Store — 2027-01-01

- The store page of Bridge 0.1.22 is public to anyone with the link. `?hl=tr` answered in Turkish and
  `?hl=en` in English. The app opens it in its own language instead of the ZIP of its release.
- Vitest (87), Rust (138, one covers both addresses), Playwright (53), Clippy for macOS and rustfmt passed.
  Installing the extension from the store and pairing it with the app were still open when this was written.
- The final 0.1.26 was notarized with these changes and signed for updates. The owner then finished the
  introduction in the installed application and saved a first rule.

---

# Plainer texts and no player name in the notch — 2027-01-01

- Slogans, taglines and decorative labels are gone from the main window, the introduction, the notch and
  the menu-bar panel, in both languages. The notch and the panel no longer show the player's name; the
  freed width gives the notch one more suggested cover beside a short title.
- Vitest (87), Playwright (53), Rust (138), Clippy for macOS, rustfmt, the notch's drawer suite and the
  menu's content suite passed. Main window captures at 1180 points in both languages and native captures of
  the notch and the panel were looked at. The part of the notch suite that moves the pointer was not run.
- Every page was then checked at 1100 and 760 points: no page overflowed, no console error, no missing
  translation. Three places where text touched the next block were given room.
- 0.1.26 was built again and notarized within minutes. `spctl` accepts the DMG with a download mark and the
  application in the update package; both hold the binary that was installed here. After a clean install the
  introduction's window opened on a relaunch. Going through the introduction in the real application, the
  update from 0.1.25, another Mac and an Intel Mac were still open when this was written.

---

# Deskody 0.1.26 packages, notarized by Apple — 2027-01-01

- First release signed with a Developer ID. This describes the first build; 0.1.26 was built again the same
  day with plainer texts (above). Apple accepted the disk image after about 36 minutes. The
  tickets are stapled to the DMG and to the application in the update package.
- Gatekeeper's check (`spctl`) accepts the DMG with a download mark, the application inside it and the one
  in the update package as "Notarized Developer ID". Both are universal, need macOS 12 and differ only in
  the stapled ticket.
- Rust (138), Vitest (87), Playwright (53), Clippy for macOS, rustfmt, the notch's drawer suite and the
  menu suites passed. The menu suite first failed on "opening does not activate Deskody" while a keychain
  question was on the screen, and passed after it. Clippy for Windows was left to CI. The part of the notch suite that moves the pointer was not run.
- With stand-ins for Apple's tools the release script stopped on a missing certificate, a missing notary
  profile, a rejection, no answer and a missing ticket. `sign` refused the 0.1.25 package, which has none.
- Running the signed application, the update from 0.1.25, the macOS permissions after the change of
  signature, a first launch on another Mac and an Intel Mac were still open when this was written.

---

# Deskody Bridge 0.1.22 for the Chrome Web Store — 2026-12-31

- The Chromium extension no longer runs a script on every site. In Chromium without a debugger, on a page
  other than YouTube Music, the app's stand-in kept receiving reports for 95 seconds with at most 1.6
  seconds between them, with and without the script; the app drops a report after 8 seconds. With the
  stand-in unreachable for the first 60 seconds, reports began 0.7 seconds after it answered. Firefox was
  not measured and keeps the script.
- The settings page is in English and Turkish and names the shared data above the button that agrees to it.
- Vitest, the Playwright extension tests and the store build in Chromium passed. The store's own check, the
  installed app with 0.1.22 and a real YouTube Music account were still open when this was written.

---

# Deskody 0.1.25 packages — 2026-12-31

- Built the universal DMG, the update package and the Bridge 0.1.21 ZIP. The DMG and the update package
  hold the same application for Apple Silicon and Intel; its ad-hoc signature is valid and it needs
  macOS 12. The extension equals the one of 0.1.24.
- After the version change Rust (138), Vitest (84), Playwright (53), Clippy for macOS and the Windows GNU
  target, rustfmt and the off-screen notch and menu suites passed. The on-screen menu suite passed before
  it, on the same native code. The part of the notch suite that moves the pointer was not run.
- Apart from the version, both lock files equal those of 0.1.24, whose dependencies were compared with
  the OSV database on the same day.
- A build numbered 0.1.24 with the panel runs on the owner's Apple Silicon Mac; the owner then asked for
  this release. The owner's signature was then checked against the application's public key. The update
  from an installed 0.1.24, an Intel Mac and a second display were still open when this was written.

---

# The notch's features in the menu bar — 2026-12-31

- Rust (138), Vitest (84), Playwright (53), Clippy for macOS and the Windows GNU target and rustfmt
  passed, as did the off-screen part of the notch suite (213 checks), whose views are now shared. The
  part that moves the pointer was not run.
- The menu test was rewritten for the panel. Off screen it covers every page, dragging, saving, errors
  and layout in both appearances. On screen it opened the panel through the status item, on the desktop
  and over another process's fullscreen window: the other application kept the front and the menu bar.
- Turning a page was abrupt in the installed build and is now animated. The test follows it frame by frame:
  one move without a bounce, the entries at the lower edge, quick clicks and closing half-way. On the real
  screen a step took about 0.1 ms, the first turn's steps 1 ms.
- It uses fixtures. The panel had not been opened by the test in the running application, nor on a second
  display, when this was written.

---

# Deskody 0.1.24 packages — 2026-12-31

- Built the universal DMG, the update package and the Bridge 0.1.21 ZIP. The DMG and the update package
  hold the same application for Apple Silicon and Intel; its ad-hoc signature is valid and it needs
  macOS 12. The ZIP equals the extension build.
- The tests of the entry below ran after the version change. The part of the notch suite that moves the
  pointer was not run. The update code did not change since 0.1.23.
- Dependencies were compared with the OSV database. On macOS only `url` 2.5.8 is affected
  (RUSTSEC-2026-0592); neither Deskody nor its macOS libraries call that function. The Windows and Linux
  dependencies have further entries that were not examined.
- The owner's signature, the update from an installed 0.1.23 and an Intel Mac were still open when this
  was written.

---

# Suggested songs in the notch — 2026-12-31

- Rust (138), Vitest (82), Playwright (53), Clippy for macOS and the Windows GNU target, rustfmt and
  the off-screen part of the notch suite passed. The part that moves the pointer was not run.
- Real reads: twenty songs with covers from the signed-out YouTube Music home page in 0.4 s, and
  twenty from the owner's Daily Mixes in 1.7 s. Nothing was played or changed.
- Reading six Spotify playlists at once lost answers and took 7 s; two at once are reliable. The list
  for saving a song read eight at once and now uses the same limit.
- The release bundle, still numbered 0.1.23, was installed on Apple Silicon. One instance runs, and settings,
  music list and pairing key are unchanged.
- The first installed build showed no suggestions for YouTube Music: Bridge 0.1.18's background script
  dropped the answer. Fixed in 0.1.19, with a test of the whole path, and installed again.
- The owner then confirmed that it works in the running app, without naming the player.
- The covers did not match the owner's home page: its first shelves hold cards, which Bridge 0.1.19
  skipped, and a second request returns the page in another order. Bridge 0.1.21 reads the page on
  screen, cards included. On the signed-out page the result stayed the same behind another page.
- A refresh button was added to the covers. On the signed-out page it went on through the shelves
  without leaving a song out. Rust (138), Vitest (84), Playwright (53), Clippy for macOS and the
  Windows GNU target and the off-screen part of the notch suite passed.
- A build numbered 0.1.24 with Bridge 0.1.21 was installed on Apple Silicon. The owner confirmed that
  it works, without naming the player.

---

# Changing up next — 2026-12-31

- Rust (135), Vitest (77), Playwright (53), Clippy for macOS, rustfmt and the off-screen drawer part of
  the notch suite passed. The rest of the notch suite, which moves the pointer, was not run.
- The extension's page script ran on the real YouTube Music page in a separate browser, signed out and
  muted: moving songs and suggestions, removing both kinds, and jumping while playing and while paused.
  The next song was then the one shown first.
- The release bundle, still numbered 0.1.23, was installed on Apple Silicon. One instance runs, and settings,
  music list and pairing key are unchanged.
- The owner then tried it in the running app and confirmed that it works, without naming the player.
  The Spotify commands were otherwise only tested with made-up queues.

---

# Deskody 0.1.23 packages — 2026-12-29

- Built the universal DMG, the update package and the Bridge 0.1.16 ZIP. The DMG and the update package
  hold the same application for Apple Silicon and Intel; its ad-hoc signature is valid and it needs
  macOS 12. The ZIP equals the extension build.
- Up next and lyrics moved to opposite ends of the player's last row and the packages were built again.
- Rust (132), Vitest (63), Playwright (53), Clippy for macOS and the full notch suite passed
  after the version change. The update code did not change since 0.1.22.
- The owner's signature was checked against the key, package and version.
- The update from an installed 0.1.22 and an Intel Mac were still to be tried when this was written.

---

# Up next and lyrics in the notch — 2026-12-29

- Rust (132), Vitest (63), Playwright (53), Clippy for macOS and the Windows GNU target and rustfmt
  passed. The full notch suite passed on macOS 27, as did its new off-screen part for the drawer.
- The native menu test failed once at "menu actions complete before dismissal" while a compile ran
  beside it and passed when repeated. Its code did not change.
- The shapes of YouTube Music's queue and lyrics and of Spotify's queue were read once from the real
  services, signed out and muted for YouTube Music. Nothing changed on the owner's accounts.
- The release bundle, still numbered 0.1.22, was installed on Apple Silicon. Settings, music list and
  pairing key are unchanged and Chrome reconnected. The owner then confirmed that up next and lyrics
  both open. Linux was left to CI.

---

# Start at login and pause on lock — 2026-12-29

- Rust (127), Vitest (56), Playwright (53), Clippy for macOS and the Windows GNU target, the native
  menu test and a release bundle passed. The bundle links ServiceManagement weakly, as macOS 12 needs.
- The native code read the lock state (unlocked) and the login item state (off) on macOS 27.
- The release bundle, still numbered 0.1.22, was installed over the published 0.1.22 on Apple Silicon.
  Settings, music list and pairing key are unchanged and Chrome reconnected.
- Not tried yet: switching the login item on in a real installation, an actual login, a real lock and
  unlock, macOS 12, and whether the login item survives an update of the ad-hoc signed application.
- The notch suite stopped twice at different checks while the owner was using the Mac and other
  applications came to the front. The notch code did not change. Linux was left to CI.

---

# Deskody 0.1.22 packages — 2026-12-29

- Only the version changed, to give 0.1.21 a first update from GitHub. The DMG and the update package
  hold the same application; the owner's signature was checked against the key, package and version.
- Rust (114), Vitest (56), Playwright (47) and Clippy passed. The CI run of 0.1.21 on `main` passed on
  macOS, Windows and Linux.
- The owner then updated an installed 0.1.21 from GitHub on Apple Silicon. The installed application
  equals the published package, its signature is valid, one new process runs and the settings, music
  list and pairing key are unchanged. Chrome reconnected. Whether macOS asked for permissions again
  was not recorded. An Intel Mac was not tried.

---

# Deskody 0.1.21 packages — 2026-12-29

- Built the universal DMG, the update package and the Bridge 0.1.15 ZIP. The DMG and the update
  package hold the same application, with valid ad-hoc signatures and the update key in both halves.
- The owner signed the update package. A separate check confirmed the key, the package and its version.
- Rust (114), Vitest (56), Playwright (47) and Clippy passed on this version.
- The universal app was not launched. No installed version could be updated from GitHub yet, because
  this is the first one that can.

---

# In-app updates — 2026-12-29

- Two isolated ARM64 builds with their own identifier, key and local server: 9.0.1 replaced itself with
  9.0.2 several times. One process was left, its signature was valid, the configuration was kept and
  the window opened again. The test copy started the installation without the button.
- Refused, with the old version left intact: another key, one changed byte, half a download, an old
  package announced as new, and a signature without a version.
- Playwright covers the banner, progress, errors, unsaved settings and the menu request with a mocked
  desktop. The native menu test covers the menu entry; one of three runs failed later, when the
  fullscreen fixture was not ready.
- Not run: a click in a real window through to the restart, an update from GitHub, an Intel Mac, an
  installation that needs an administrator, and permissions after an update.

---

# Development tool advisories — 2026-12-29

- Vite 6.4.6 and Vitest 4.1.12 (from 3.2.7), with `semver` and `source-map-js` updated, clear all
  npm advisories. `npm audit` reports none after a clean `npm ci`.
- The built frontend is byte-identical to the one before the update. Vitest (56), Playwright (40) and
  Rust (109) passed, and the macOS app bundle was built. Windows and Linux were not run locally.

---

# Deskody 0.1.20 packages — 2026-12-29

- Built the universal DMG and the Bridge 0.1.15 ZIP. The DMG checksum and strict ad-hoc signature
  passed for both architectures; both contain the new key check and neither the distrusted root.
  The ZIP matches the extension source.
- Rust (109), Vitest (56), Playwright (40), Clippy and the native Spotify test passed on this version.
- The universal app was not launched, and the Intel half has not run on an Intel Mac. The same code
  ran locally as an ARM64 build numbered 0.1.19.

---

# Security review fixes — 2026-12-29

- Rust tests (109), Vitest (56), all 40 Playwright tests, Clippy and rustfmt passed. The macOS app
  bundle was built; it no longer contains the distrusted emSign ECC G3 root.
- The Chromium test showed that a script on any site could read the pairing key before the change
  and is denied after it. Unit tests cover four programs that pose as Deskody on its port.
- The native Spotify test accepts the installed tool and rejects it after one changed byte, as well
  as unsigned, ad-hoc and Apple-signed files. A stand-in application with a copied identifier ran
  its own tool before the change and is refused after it.
- The build was installed locally with settings and pairing unchanged. The running app answered the
  key check correctly and refused website, wrong-host and wrong-key requests. The owner then saw the
  extension report a connection in Chrome; its loaded version was not checked separately.
- Not run: Firefox, Windows and Linux.
  The signature is checked just before the tool starts; replacing the file in between is not covered.

---

# Rules page in the notch — 2026-12-29

- The full native notch suite passed on a desktop Space and over an external fullscreen app. New
  steps cover the header button, switching between pages, rule order, hit testing, several switches flipped in a
  row, a failed change, and turning pages of equal height. The native menu suite passed too; the
  menu now shares its rule order with the notch.
- Clippy for the macOS desktop app, the core Rust tests, Vitest and the language Playwright tests
  passed. English and Turkish captures of the player and the page were inspected.
- The tests used fixture rules. The build was then installed locally with settings and pairing
  unchanged, and the owner confirmed that it works. VoiceOver was not run.

---

# Ten-second skips and saving to playlists in the notch — 2026-12-27

- Rust tests (101), Clippy for the macOS desktop app, Vitest and all 38 Playwright tests passed.
  The extension test now covers the playlist answer and a save through a mocked signed-in page.
- The full native notch suite passed on an idle Mac: the desktop Space, keyboard focus and an
  external fullscreen app. This also covers the pin, lists, queue and likes below.
- The unpacked Bridge 0.1.11 ran on the live music.youtube.com, signed out and muted, in a
  temporary Chromium profile. Skips of ten seconds landed at the requested positions. Listing
  playlists and saving were refused with a sign-in message, and `canSave` was false.
- A read-only run against the signed-in Spotify app read five playlists, up to 261 songs and
  42 KB. None belonged to the user, so none was offered.
- Afterwards the play symbol moved from the row's right edge onto its cover. It appears
  only under the pointer. The full suite, with new checks for this, passed again on the idle Mac.
- Not tested: the playlist answer of a signed-in YouTube Music account (its shape comes from
  the page's own code), and saving a song to a real playlist on either service.

---

# Pin, music lists, queue and likes in the notch — 2026-12-27

- Rust tests, Clippy for the macOS desktop app, Vitest and all 38 Playwright tests passed.
- The unpacked Bridge 0.1.10 ran on the live music.youtube.com, signed out and muted, in a
  temporary Chromium profile. A song and a 100-item playlist were added without changing the
  current track, next moved to the queued song, and a like was refused with a sign-in message.
- An isolated debug copy of the app, with its own identity and settings, starred two live
  results. Both were listed after a restart, and removing one updated the stored file.
- The desktop-Space half of the native notch suite passed on an unlocked screen, including
  keyboard focus. The external fullscreen half stopped when Google Chrome came to the front,
  and a repeat stopped in the typing step with another application in front. The Mac was in use
  both times, so the cause is unconfirmed. The full suite passed later that day; see above.
- The first installed build sent a like as `1` instead of `true`, which Rust rejected for every
  player. The suite now checks the JSON type.
- Not tested: likes on a real account, adding to a real Spotify queue, the Spotify Web API
  queue, and pinning from the running app.

---

# Mixed music search — 2026-12-27

- Live, read-only searches passed for Spotify and YouTube Music in every kind. "lattice
  spider dance" returns Lattice's video, as on YouTube Music's own page. Spotify returned no
  video type.
- On music.youtube.com, the in-page navigation used by the extension opened two albums by
  their `OLAK5uy_` playlist, and the page contained the first-song link the extension follows.
- An empty YouTube Music answer nests its message one level deeper than the parser expected,
  which reported an unreadable response. It now reports no results.
- The native notch suite passed on a desktop Space and over an external fullscreen app, with
  new checks for the kinds, their labels and Spotify. Rust tests, Clippy for macOS, Vitest and
  the app, tray, language and introduction Playwright tests passed.
- An isolated debug copy of the app, with its own identity and settings, ran the same query
  from its real notch: twelve songs, videos and playlists appeared with covers, Lattice's video
  first. Its album search reported no results.
- Not tested: starting a result in a real Spotify or YouTube Music session, and mixed search
  through the Spotify Web API.

---

# Music search in the notch — 2026-12-27

- The native notch suite passed on a desktop Space and over an external fullscreen app.
  New steps cover keyboard focus and its release, request order, playlists, scrolling,
  errors, Escape and closing. The frontmost application never changed.
- A separate probe confirmed that another application's window loses the keyboard while
  the panel is key and regains it after `resignKeyWindow`, without being deactivated.
- An isolated debug copy of the app, with its own identity and settings, searched the live
  YouTube Music catalogue from its real notch: songs, playlists and covers appeared, and
  choosing one without a player showed the error. The live read-only Rust searches for
  songs and playlists passed for Spotify and YouTube Music.
- Core Rust tests, Clippy for macOS, Vitest and the app, tray and language Playwright
  tests passed.
- Not tested: starting a chosen result in a real Spotify or YouTube Music session, playlist
  search through the Spotify Web API, typing on a physical keyboard, and input methods.

---

# Deskody 0.1.19 introduction and permissions — 2026-12-25

- Browser tests with a mocked desktop cover the first-installation introduction:
  resuming, skipping, a failed save, granting, refusing and skipping each macOS
  permission, no permission request before its button is pressed, the direct
  extension download, and Windows without the permission step.
- The owner tried the introduction and its real macOS permission prompts in a
  temporary configuration and reported that they worked. Normal settings opened
  without the introduction and were unchanged.
- Vitest, Playwright, core Rust tests, Clippy for macOS, and the native Spotify,
  notch and menu suites were run for 0.1.19. Windows and Linux were not run.
  The notch fixture failed once at "hover expands native controls without
  activation" and then passed three consecutive runs; the notch code is unchanged.

---

# Deskody 0.1.18 version alignment — 2026-12-15

- Aligned the app version in the npm, Cargo and Tauri metadata. The production
  frontend build, Vitest, locked Rust tests and locked macOS desktop check passed
  with 0.1.18.

---

# Expanded notch artwork transition — 2026-12-15

- The AppKit fixture kept the enlarged cover visible while replacement artwork
  loaded, faded to the incoming cover, removed the outgoing layer after the fade,
  and faded to the music note when the loading deadline elapsed. The compact
  cover was ready when the panel collapsed again.
- The native notch and menu suites, language preference checks, Vitest and core
  Rust tests passed.
- Built and installed the signed local bundle. Verified one running instance
  with matching settings and browser pairing files.

---

# Notch artwork and tint transitions — 2026-12-15

- The native notch fixture held the outgoing cover and tint through delayed
  artwork and consecutive skips, crossfaded both on delivery, released the
  outgoing artwork layer after the fade, and faded to the note and neutral bars
  when the deadline elapsed. Inspected the compact render with the cover loaded.
- The native notch and menu suites, language preference checks, Vitest and core
  Rust tests passed.
- Built and installed the signed macOS bundle. Verified one running instance
  with settings and browser pairing files matching their pre-installation contents.

---

# Album-tinted notch waveform — 2026-12-15

- Native fixtures verified seven distinct audio bands, the seven-bar layout,
  tint from the current cover, a readable tint from a dark replacement cover,
  and neutral bars when artwork is unavailable. The notch and menu suites passed.
- Frontend, Rust, bilingual settings and desktop Clippy checks passed. Installed
  the signed local build and verified one running instance with matching settings
  and browser pairing files.

---

# Eight-band notch waveform — 2026-12-15

- Native fixtures verified eight narrow bars, separate frequency responses in
  stereo, the highest bands on a 16 kHz input, visible quiet signals, quick
  attacks, and a return to dot-sized resting bars. The native notch and menu
  suites passed, including the fullscreen overlay and Reduce Motion.
- The bilingual settings checks, frontend and Rust tests and the macOS bundle
  build passed. The updated local app was installed and running with matching
  settings and browser pairing files. Audio response checks used generated tones.

---

# Notch during physical Spaces swipes — 2026-12-15

- On macOS 27.2.1, a narrow in-memory screen sample compared test panels during
  physical trackpad swipes in both directions. The panel in an app-owned overlay
  Space stayed visible in every sampled swipe frame. The standard AppKit fullscreen
  panel dropped out during the transition.
- The native notch suite passed with overlay membership required, including
  fullscreen exclusion in desktop-only mode, hover, media controls and teardown.
  The native menu suite and the signed local app build passed.
- Replaced the installed 0.1.17 with this build. Verified that the running notch
  was on screen in its own overlay Space and that both settings and browser
  pairing files matched their pre-installation contents.

---

# Notch continuity across Spaces — 2026-12-15

- The native notch fixture passed with default settings in a regular desktop
  Space and with fullscreen opt-in in another app's fullscreen Space. Space
  notifications kept the same panel, open controls, ongoing morph and explicit
  collapse. The fullscreen fixture verified continued exclusion by default.
- The native menu suite, eight Playwright language and preference tests, 28
  Vitest tests, 71 offline Rust tests and the macOS desktop build passed.
  Physical trackpad swipes were outside this run.
- Installed the local 0.1.17 app over 0.1.16 after moving the previous bundle
  to the local backup directory. Verified the installed signature and binary,
  one running instance, and matching settings and browser pairing files before
  and after startup.

---

# Version preparation — 0.1.16 / 2026-12-13

- Aligned Deskody's app version across the frontend, Rust and Tauri manifests
  and lockfiles. This build includes Spotify and YouTube Music song search,
  album covers, the collapsible manual-link field and the physical-notch
  edge fix below.
- Rechecked the version across all app metadata. The 28 Vitest tests,
  71 offline Rust tests and 11 Playwright app tests passed.
- Built and installed the 0.1.16 macOS app after backing up the prior bundle.
  Verified the installed version, signature and binary. One instance was
  running from the installed bundle with unchanged settings and pairing files.

---

# Collapsed notch edge — 2026-12-13

- The native fixture reproduced the collapsed outline extending past the
  physical camera safe area before the fix. On the tested 2× display, the
  corrected compact and plain captures painted through row 63 of the
  64-pixel camera band. Every row below it was transparent.
- The native notch and menu suites passed, including external fullscreen.
  The 71 offline Rust tests and six Playwright language and preference
  tests passed. Built and installed the macOS app. Verified the installed
  signature and binary, a single running process, and unchanged settings
  and pairing files.

---

# Rule song search — 2026-12-13

- Follow-up UI change on the same date: the manual link field starts collapsed, closes on song selection and reopens on invalid link submission. The 28 unit tests and 17 app/language Playwright tests passed. Rebuilt the macOS app, backed up the previous installation and verified the installed signature, binary equality, single running instance and unchanged settings and pairing files.

- On macOS, the production search functions returned matching title and artist for a public example query using the running Spotify desktop CLI and the anonymous YouTube Music catalogue. Both produced links accepted for the selected source. The live checks also downloaded and validated the first cover from each service. Reproduce with `npm run test:rust -- search::tests::live_ -- --ignored`. These checks issue no playback commands.
- `npm run check` passed with 28 unit tests. The 71 offline Rust tests, desktop Clippy, Rustfmt, native Spotify resolver test and 28 Playwright app/language/tray tests passed. UI tests simulate catalogue responses at the IPC boundary and cover stale results, keyboard and mouse selection, persistence, error recovery and manual replacement. The picker tests use generated PNG fixtures to check early, delayed and stale cover delivery, unchanged row height and no saved image data. A broken image leaves the fallback icon and selection usable.
- Built the local ad-hoc signed macOS app. No real playback test. Spotify Web API response parsing used fixtures. No Windows or Linux runtime test.

---

# Version preparation — 0.1.15 / 2026-11-18

- App metadata aligned to **0.1.15** in `package.json`, both root package-lock entries, the Deskody Cargo package/lock entry and `tauri.conf.json`. The UI derives its version from the package. Deskody Bridge remains independently versioned at **0.1.9**.
- This version includes the notch fullscreen/edge interaction work, faster paired YTM commands and coherent timeline/provider-label fixes documented below. The preceding local acceptance and installation entries intentionally retain their actual tested/installed 0.1.14 version.
- Rechecked after the version bump: `npm run check` (production frontend build and 27 Vitest), 57 core Rust tests, version consistency and `git diff --check` passed. The earlier 17 Playwright and native desktop/fullscreen acceptance results below apply to the same behavior before this metadata-only bump; they were not rerun for the version number alone.

---

# YouTube Music timeline corruption correction — 2026-11-18

- Reproduced two failures before fixing them: a 158-second content timeline was reported as the raw stream's 238 seconds, and an older asynchronous state read was sent with the acknowledgement of a newer seek/skip command. The prior UI-preview test did not cover these source/concurrency differences.
- `music-page.js` now reads content duration/current time together from the loaded player API and seeks through that same player's `seekTo`. Scoped media fallback is retained only when that API pair is absent. Inconsistent loaded/response identity or content length suppresses position/seek instead of reusing a previous stream's clock. Missing metadata still supports actual-progress verification. Raw stream lengths/offsets are not combined with content-time seek targets. Reports capture their acknowledgement/error generation before awaiting state; completion queues a separate fresh report.
- Live inspection also showed that YTM's visible total is not represented by one universal rounding rule. Added optional, validated `Player.displayDuration` for the current progress bar's total. Its clock must agree with the loaded content, and its length is bounded near the exact duration; previous-track bar values are discarded. It is only a label: `duration` remains precise and transport validation/ranges never use `displayDuration`. Legacy fields default normally, old nested-player readers ignore the optional field, native non-YTM adapters set no provider label.
- Regression coverage: 2:38 content vs 3:58 raw stream; seek at 2:34; mixed loading samples; the next track's own duration; stale track IDs; absent/invalid APIs and metadata; asynchronous old-state/new-ack races for seek and next; provider total 4:00 with exact duration 240.15; and rejection of seek positions beyond actual duration even when a longer label is displayed. The real Chromium extension fixture exercises mixed clocks and subsequent track metadata; React/native tests keep seek ranges precise.
- Final checks: production ARM64 app build; 27 Vitest (including extension JS tests via `vitest.config.ts`), 57 core Rust, 17 Playwright language/tray/extension scenarios; native notch and menu in current/external fullscreen Spaces; desktop Clippy, Rustfmt, extension packaging and `git diff --check` passed. New JS test sources are excluded from packaged extensions. Cross-platform native constructors were aligned; Windows/Linux runtime was not retested.
- Installed the final app at `/Applications/Deskody.app` (0.1.14), verified signature/new binary equality and one running instance; settings/pairing contents were unchanged. Previous app: `.tools/installed-backups/20261118-014155/Deskody.app`. Reloaded the Chromium extension as Deskody Bridge 0.1.9 and refreshed the YTM PWA. Live page inspection confirmed matching player/bridge time with `canSeek=true`; final native/YTM UI comparison showed the same 2:33 total. The exact 158/238-second corruption scenario was validated in controlled fixtures, not claimed as a captured real-account reproduction. No DMG rebuilt.

---

# Media responsiveness and Space continuity — 2026-11-18

- Added negotiated, authenticated `GET /commands` long-poll delivery (20-second maximum; existing Host/Origin/Bearer validation). Deskody Bridge 0.1.8 deduplicates simultaneous POST/long-poll delivery, publishes command acknowledgements with fresh media state immediately and coalesces overlapping report requests. Old combinations retain heartbeat delivery. The Chromium fixture delivers pause exclusively through the new channel (POST command delivery disabled) and verifies acknowledgement within one second; this is a fixture bound, not a live-account latency benchmark. Existing navigation/cancellation, volume/mute, audible output and duplicate-command checks passed.
- Interactive YTM validation reads only the paired player's metadata, avoiding unrelated native app discovery. Manual transport/play/pause publishes fresh selected-player state before acknowledgement, without waiting for a context scan. Rust covers command-channel authentication/wakeup/disable, targeted discovery isolation and the snapshot state visible immediately after seek completion.
- Notch scrubbing continuously previews elapsed time, freezes total duration during the gesture and dispatches one seek on release. Notch/main/tray retain a three-second bounded preview so older snapshots cannot pull the thumb back; fresh matching samples or track changes release it. Native tests cover near-end label stability and stale/fresh seek samples; Playwright covers a delayed paused seek at the end of a track and cancellation after track identity changes.
- Fullscreen opt-in retains the existing stationary notch surface and expansion state across Space-change notifications; desktop-only mode retains collapse/exclusion. Avoiding reordering and transient interaction teardown prevents Deskody-induced flicker. Native fixtures cover state retention/focus in the current and external fullscreen Spaces. Physical touchpad-swipe compositing across arbitrary monitor arrangements remains macOS/device acceptance, not an automated frame-by-frame guarantee.
- Production ARM64 app build, `npm run check` (14 Vitest), 56 core Rust tests, 15 Playwright language/tray/extension tests, native notch/menu tests, desktop Clippy, Rustfmt, extension packaging and `git diff --check` passed.
- Installed `/Applications/Deskody.app` (0.1.14), verified strict ad-hoc signature, new binary equality/difference from backup, one running instance and unchanged settings/pairing contents. Previous app: `.tools/installed-backups/20261118-010532/Deskody.app`. Reloaded the existing Chromium extension from `dist-extensions/chromium`, confirmed version 0.1.8, refreshed the YouTube Music PWA and observed live media metadata reaching the installed notch. No real-account transport timing benchmark was run. No DMG rebuilt; older macOS and Windows/Linux runtime remain outside this local acceptance.

---

# Notch fullscreen and top-edge interaction — 2026-11-18

- Added `notchFullscreen`, default false for new and legacy settings. English/Turkish settings save independently of unfinished form edits, survive restart and retain committed state on storage errors. Rust verifies legacy defaults, persistence and presentation changes without playback restart/cancellation.
- The panel reaches the physical screen top instead of being constrained below the menu bar. Hover includes the top edge, rejects adjacent-display coordinates above the host and revalidates current pointer/buttons before opening. Explicit collapse suppresses reopening until the pointer leaves. Six synthetic display sizes/origins (including negative and vertically stacked coordinates) cover edge calculations; these are geometry checks, not six physical monitor tests.
- Native notch fixture passed on desktop and in another process’s actual fullscreen Space: hidden by default with monitors/polling/decoration stopped, opt-in/off in place, retained media views when recreating the window, top-edge hover, controls, close grace, focus/Space preservation and teardown. WindowServer retains fullscreen eligibility on existing panels; preference changes therefore recreate only the NSPanel with `FullScreenNone` or `FullScreenAuxiliary`. No private Space APIs, screen capture or Accessibility permission is needed. Native menu tests also passed on desktop/fullscreen, sequentially after notch tests.
- The production link exposed Clang’s `___isPlatformVersionAtLeast` helper from `@available`; the native guard now uses the project’s existing `NSProcessInfo` pattern. The subsequent production app build and desktop Clippy passed.
- `npm run check`: production build + 14 Vitest passed. Core Rust: 54 passed. Playwright language/settings + tray/media: 13 passed. macOS desktop Clippy (`--all-targets -- -D warnings`), Rustfmt and `git diff --check` passed. Expanded native fixture screenshot inspected.
- Native tests use fixtures, do not alter real playback/settings and temporarily move/restore the pointer. Physical hot-plug, older macOS versions, Stage Manager and arbitrary multi-monitor arrangements still need device acceptance; see [NOTCH.md](NOTCH.md). Built the ARM64 production `.app` and installed `/Applications/Deskody.app` at the owner’s request; version remains 0.1.14. Strict ad-hoc signature verification passed, the installed binary matches the new build and differs from the backup, one running instance was verified, and settings/pairing file contents were unchanged. Previous app: `.tools/installed-backups/20261118-004356/Deskody.app`. Opened the installed Settings UI and verified the new Turkish fullscreen switch is present and off. No DMG was rebuilt.

---

# Notch refinements — same 0.1.14 / 2026-10-13

- Added `notchNowPlaying`, enabled by default for new/legacy settings. Settings saves it independently of the notch itself and unfinished form edits. Disabling it hides collapsed artwork/indicator, restores physical notch width and stops compact observation; hover controls remain available. Rust persistence/runtime tests and the English/Turkish Playwright flow passed, including restart, failed storage and retention while the parent notch is disabled.
- Expanded content height changed from 230 to 172 points (about 25% less), retaining the camera-safe header. Opening/closing now uses a non-overshooting damped morph and coordinated content/wing crossfades. Native fixture tests passed in the current Space and another process's fullscreen Space, including actual control hit testing, intermediate closing geometry and rapid reversal without a geometry jump. The harness now places the cursor outside the notch before startup/re-enabling to avoid incidental hover during lifecycle assertions.
- `npm run check`: TypeScript/Vite + 14 Vitest passed. Core Rust: 54 passed. Playwright language/settings + tray/media: 12 passed. macOS desktop Clippy (`--all-targets -- -D warnings`), Rustfmt and `git diff --check` passed. Screenshots of the smaller expanded host and plain collapsed notch were captured and visually inspected. Windows x64 GNU desktop `cargo check --offline` also passed; this is a compile check, not a Windows runtime test.
- This refinement preserves app version **0.1.14** at the owner's request. Extension unchanged. Native tests use fixture media/callbacks, without changing real playback or personal settings; physical sleep/hot-plug and older macOS versions retain the acceptance limits in [NOTCH.md](NOTCH.md).
- Rebuilt ARM64 app/DMG and installed `/Applications/Deskody.app`; strict ad-hoc signature, DMG checksum and one running instance verified. User settings/pairing files unchanged. Previous installation backed up under `.tools/installed-backups/20261013-001434/`. The DMG path remains `src-tauri/target/release/bundle/dmg/Deskody_0.1.14_aarch64.dmg`; its new SHA-256 is `d78a1d6c6b6a4a4a802f229c1e22962c666379dde14b763405cdc8c9ee2d30a8`. The initial-build checksum below is historical and no longer identifies the current DMG. Not notarized.

---

# Initial Deskody Notch build — 0.1.14 / 2026-10-13

- `python3 scripts/test-native-notch.py`: gerçek AppKit notch host'u normal Space ve başka sürecin tam ekran Space'inde geçti. Hover gecikmesi, ayrılma/geri dönme toleransı, gerçek NSView hit testing, kamera altı yerleşim, kapak, hedefli önceki/sonraki/seek payload'ları, duraklatılmış seek, hata sonrası committed durum, kapatma/yeniden açma, suspend/wake bildirimleri, Reduce Motion ve teardown doğrulandı. Ön uygulama/Space korunur. Test kendi fixture metadata'sını ve callback'ini kullanır; gerçek müzik çalmaz, kullanıcı ayarlarını değiştirmez; fareyi geçici taşıyıp geri koyar.
- `python3 scripts/test-native-menu.py`: normal ve ayrı tam ekran Space'te başarılı. Yeni notch menü tercihi ve checkmark'ı, mevcut akış/kural kontrolleri ve hedefli medya komutları sınandı.
- `npm run check`: TypeScript/Vite üretim derlemesi ve 14 Vitest başarılı. Rust çekirdek testleri: 54 başarılı. Sunum tercihlerinin oynatma/iptal/gate durumunu koruması, eski ayarlardaki varsayılan notch tercihi ve kalıcı kayıt doğrulandı. Ana uygulama/tray/dil Playwright dosyaları (20 test) geçti; notch tercihi ilgisiz kaydedilmemiş alanı korur ve depolama hatasında geri alınır.
- macOS desktop tüm target'lar Clippy `-D warnings`, Rustfmt ve `git diff --check` başarılı. Windows x64 GNU için varsayılan desktop feature ile `cargo check --offline` başarılı. Windows kurulum/runtime testi yapılmadı; notch yalnızca macOS'ta derlenir, diğer platformların paneli korunur.
- ARM64 `.app`/`.dmg` üretildi. Ad-hoc imzanın strict doğrulaması ve `hdiutil verify` başarılı. `/Applications/Deskody.app` 0.1.14 kuruldu, tek çalışan örnek ve ayar/eşleştirme dosyalarının içeriklerinin aynı kaldığı doğrulandı. Önceki uygulama `.tools/installed-backups/20261013-000203/` altında yedeklendi. Deskody Bridge değişmedi; yeniden yüklemek gerekmez.
- Görsel fixture ekran görüntüleri `/tmp/deskody-notch-compact.png` ve `/tmp/deskody-notch-expanded.png` incelendi. Fiziksel ekran takıp çıkarma, gerçek sistem uykusu, diğer notch uygulamalarıyla çakışma ve tüm macOS sürümleri ayrıca cihaz üzerinde test edilmedi. [Tasarım, araştırma ve test sınırları](NOTCH.md). Notarization uygulanmadı.

DMG: `src-tauri/target/release/bundle/dmg/Deskody_0.1.14_aarch64.dmg`

SHA-256: `ba7d70978464a7b867d09e85a83458dd39cda9b5cf3cc9d94e9a3404531a359f`

---

# Windows test paketi — 0.1.11 / 2026-09-11

- `dist-releases/Deskody-0.1.11-Windows-x64-test.zip` üretildi: 2.752.684 bayt. NSIS kurulum EXE'si, Deskody Bridge 0.1.6 Chromium klasörü, Türkçe kurulum ve test sonuç formu, build bilgisi ve SHA-256 listesi içerir. Toplam 14 dosya; kişisel ayar/eşleştirme dosyası yoktur.
- Uygulama Mac üzerinde `x86_64-pc-windows-gnu` hedefi, MinGW-w64 ve Tauri'nin production/custom-protocol derlemesiyle üretildi. NSIS 3.11 paketlemesi başarılı. Windows runtime testi yapılmadı; bu paket arkadaş kabul testi içindir. Güncel Windows 10/11 x64 Intel/AMD hedeflenir.
- Kurulum EXE'si 7-Zip ile açıldı. İçindeki `deskody.exe` ve `WebView2Loader.dll` derleme çıktılarıyla byte eşit ve her ikisinin PE machine alanı AMD64 olarak doğrulandı. Ana uygulama Windows GUI subsystem kullanır. Import listesinde WebView2Loader dışındaki bağımlılıklar Windows sistem/UCRT kitaplıklarıdır; ek MinGW runtime DLL gereksinimi görünmedi.
- NSIS script'inde WebView2Loader kurulumu ve WebView2 runtime yoksa Microsoft bootstrapper indirme yolu doğrulandı. Kurulum imzasızdır. Gerçek Windows üzerinde SmartScreen, WebView2 indirme/kurma, tray, medya/odak ve kaldırma davranışları henüz test edilmedi.
- ZIP CRC testi, tüm iç dosyaların SHA-256 karşılaştırması ve eklentinin kaynak paketle byte eşitliği başarılı. `scripts/run.mjs` CLI sürüm komutu, Node sözdizimi, Prettier ve `git diff --check` başarılı.
- Önceki GitHub Windows job'u (run 34445696267) Rust/Clippy kontrollerini geçmiş, `.cmd` üzerinden Tauri başlatırken `"node" is not recognized` hatasıyla paketlemede durmuştu. `scripts/run.mjs` şimdi JavaScript giriş noktasını mevcut Node ile shell olmadan başlatır. Windows workflow'una test ZIP'i üretme/artifact adımı eklendi; bu yerel değişiklikler GitHub'a push edilmedi ve yeni CI koşusu başlatılmadı.
- Windows Spotify URI başlatma bu sürümde Web API gerektirir. Mac Spotify CLI çözümü Windows'a aktarılmadı; paket rehberi bu sınırı açıkça belirtir.

ZIP SHA-256: `4ad12b3b78a9ecc9720d06eb08f5ec4db239f3de2dee831a49513f1c78475060`

Tekrar üretme: [WINDOWS-BUILD.md](WINDOWS-BUILD.md).

---

# Deskody doğrulama — 0.1.11 / 2026-09-10

- Spotify 1.2.99.317’nin kendi `spotify_cli` aracı kullanılarak gerçek masaüstü oynatma doğrulandı. AppleScript `play track`/PCtx ve odak geri alma koruması kaldırıldı. Premium, Developer hesabı veya Spotify Web kullanılmadı.
- `python3 scripts/test-native-spotify.py --live spotify:track:4LhgwcTWwJQc6DFTkLXVEc --seed spotify:playlist:37i9dQZF1EIWSf6WayhJZ9`: üretim Rust fonksiyonu ile önce farklı listeden içerik, ardından hedef şarkı. Hem normal hem gerçek tam ekran fixture’da başlangıç parçasının hedeften farklı olduğu doğrulandı; komut kodu 0, doğru track ID, playing=true, **Spotify activated=0**, özgün ön uygulama ve Space korundu. Fare/üçüncü uygulama aktivasyonu yoktu. Seed’siz iki senaryoda da önceki test geçti. Başlangıçtaki duraklatılmış durum testten sonra geri getirildi.
- 47 Rust testi başarılı; yedi yeni CLI testi yerel cihaz, transfer onayı, hata halinde durma, URI güvenliği ve beklenmeyen yanıt davranışını kapsıyor. `npm run check`: TypeScript/Vite üretim derlemesi ve 10 Vitest başarılı. macOS tüm target’lar Clippy `-D warnings`, Rustfmt, native resolver testi ve `git diff --check` başarılı.
- macOS ARM64 app/DMG üretildi. Ad-hoc imza strict doğrulaması ve `hdiutil verify` başarılı. `/Applications/Deskody.app` 0.1.11 kuruldu, tek çalışan örnek doğrulandı; kullanıcı ayarları ve tarayıcı eşleştirme dosyalarının hash’leri değişmedi. Önceki kurulum `.tools/installed-backups/20260910-093050/` altında.
- Yeni oynatma yolu macOS ile sınırlıdır; Windows/Linux çalışma zamanı ve yeni paketleri bu değişiklikte test edilmedi. Başka fiziksel Spotify Connect cihazına aktarım canlı test edilmedi; hedef seçimi ve başarısız aktarım Rust fixture’larıyla sınandı. Eklenti değiştirilmedi. Apple notarization uygulanmadı. Spotify’ın diğer/eski dağıtımlarında CLI bulunacağı veya aynı şemayı koruyacağı garanti edilmez; eksik araç güncelleme hatası üretir, pencereyi aktive eden fallback yoktur. [Araştırma ve uygulama ayrıntıları](SPOTIFY.md).

DMG: `src-tauri/target/release/bundle/dmg/Deskody_0.1.11_aarch64.dmg`

SHA-256: `24485a072c4261a3f8773e5c33559e9a17187f441916c7047749c1cc7eaf539c`

---

# Deskody doğrulama — 0.1.6 / 2026-09-07

- Uygulama/pencere/tray/izin/OAuth/HTML başlıkları Deskody; eklenti ve eşleştirme sayfası Deskody Bridge olarak güncellendi. Rust/npm paket ve executable adları deskody. Kural dışa aktarma adı deskody-rules.json.
- Sol alt sürüm etiketi package.json sürümünü okuyor. Playwright, HTML başlığını Deskody, sidebar markasını Deskody ve etiketi v0.1.6 olarak doğruladı; ekran görüntüsü gözle incelendi.
- 36 Rust, 7 Vitest ve 8 Playwright arayüz testi başarılı. macOS Clippy tüm target’lar için -D warnings ve üretim frontend/release derlemeleri başarılı.
- Masaüstü paketleri ve Chromium/Firefox eklenti manifestleri 0.1.6 olarak eşleşiyor. Eklenti paketlerindeki JS dosyaları kaynakla byte eşit. Medya content script/protokolü değiştirilmedi; önceki medya kabul testlerinin sonuçları önceki kayıtlardadır.
- Deskody.app ve Deskody_0.1.6_aarch64.dmg üretildi; codesign strict doğrulaması ve hdiutil checksum kontrolü geçti. Yeni binary adı deskody ve mevcut OS bundle kimliği doğrulandı.
- /Applications/Deskody.app kuruldu ve açıldı; tek örnek çalışıyor. Eski /Applications/Music Optimizer.app yedeklendi, o adla ikinci kurulum bırakılmadı. Ayar/eşleştirme dosyalarının kurulum öncesi/sonrası hash’leri aynı.
- Yedek: .tools/installed-backups/20260907-090144/. Bundle/ayar/keyring/Firefox kimlikleri uyumluluk için korunuyor; eski önizleme verisi okunabiliyor.
- Kurulu tarayıcı uzantısındaki yeni adın görünmesi için kullanıcı mevcut uzantıyı Reload ile yeniden yüklemeli. Eşleştirme anahtarı değişmedi; açık YTM sayfasının content script olay adları uyumlu kaldı.
- Windows/Linux yerel paketleri bu isim değişikliği sırasında çalıştırılmadı; CI paket ve artifact adları Deskody olarak güncellendi.

DMG: `src-tauri/target/release/bundle/dmg/Deskody_0.1.6_aarch64.dmg`

SHA-256: `e2dc7850e10ea7c13fab92e9f1b6fe7a6015d4524a08942b74c64da184122782`

---

# Önceki doğrulama — 0.1.5 / 2026-09-06

- Bu Mac üzerinde gerçek katalog taraması 110 uygulama buldu. Visual Studio Code (`com.microsoft.VSCode`), Preview (`com.apple.Preview`), Microsoft Word ve Excel kimlikleri doğrulandı. Tekrarlanabilir kontrol: `cargo run --no-default-features --example list_applications` (src-tauri manifesti).
- Rust: 36 test; TypeScript/Vitest: 7 test; Playwright arayüz: 8 test başarılı. Yeni testler çoklu uygulamanın OR eşleşmesini, kesici önceliğini, eski ayarların roundtrip’ini, boş/yinelenen/geçersiz seçim reddini, binary plist okumasını ve Linux desktop entry ayrıştırmasını kapsıyor.
- Arayüzde arama → VS Code + Preview seçimi → playlist ile kayıt → yeniden açma → katalog mevcut değilken seçili uygulamayı koruma → birini kaldırıp yeniden kayıt doğrulandı. UI kataloğu açıkça IPC fixture’ı; gerçek 110 uygulamalı katalog ayrıca Rust üzerinden okundu.
- React/TypeScript üretim derlemesi, macOS tüm target’lar için Clippy (`-D warnings`) ve biçimlendirme başarılı.
- Windows x86_64 GNU ve Linux x86_64 GNU çekirdek/adaptör çapraz derleme kontrolleri başarılı. Proje içindeki Rust sysroot ve Zig cache kullanıldı. Bu kontroller Windows PowerShell kataloğunu veya Linux compositor’ını fiziksel cihazda çalıştırmaz.
- macOS ARM64 .app/.dmg üretildi; imza ve disk görüntüsü checksum kontrolleri başarılı. `/Applications/Music Optimizer.app` 0.1.5 olarak açıldı, tek çalışan örnek doğrulandı. Ayarlar ve eşleştirme dosyaları kurulum öncesi/sonrası hash karşılaştırmasında değişmedi.
- Önceki uygulama: `.tools/installed-backups/20260906-234647/Music Optimizer.app`.
- Tarayıcı eklentisi 0.1.4 olarak korundu. Bu sürüm medya geçiş protokolünü değiştirmez; önceki eklenti/ses testleri aşağıdaki 0.1.4 kaydına aittir.

DMG: `src-tauri/target/release/bundle/dmg/Music Optimizer_0.1.5_aarch64.dmg`

SHA-256: `e10ce5b11376b426991bfb61925575d07fbf9cfd885848d90a3ddb97afba963d`

---

# Önceki doğrulama — 0.1.4 / 2026-09-06

- Rust: 32 test; TypeScript/Vitest: 6 test; Playwright: 7 arayüz ve 1 kapsamlı eklenti testi başarılı. Arayüz ve son eklenti doğrulaması ayrı koşularda tamamlandı.
- macOS tüm target'lar için Clippy (`-D warnings`), Rustfmt ve değiştirilmiş JS/TS dosyalarının Prettier biçimlendirmesi başarılı.
- macOS ARM64 `.app` ve `.dmg` üretildi; `codesign --verify --deep --strict` ve `hdiutil verify` başarılı.
- `/Applications/Music Optimizer.app` 0.1.4 olarak güncellendi ve tek çalışan örnek doğrulandı. Ayarlar/eşleştirme dosyaları kurulum ve açılış öncesi/sonrası SHA-256 karşılaştırmasında değişmedi. Eski uygulama `.tools/installed-backups/20260906-230913/Music Optimizer.app` altında.
- Chromium ve Firefox paketleri 0.1.4; paket script'lerinin kaynakla byte eşitliği doğrulandı. Çalışan Chrome eklentisi otomatik yeniden yüklenmedi; kullanıcı **Reload** ve açık YouTube Music/PWA için bir yenileme yapmalı.

## Ses ve zaman aşımı regresyonu

Gerçek Chromium eklentisi, loopback HTTP komutları ve yerel YTM SPA test sayfası kullanıldı. Test artık sıfır örnekli sessiz WAV yerine 440 Hz PCM içeriyor. Playwright'ın headless modda varsayılan `--mute-audio` bayrağı ilk ses çıkışı kontrolünü engelledi; yalnızca bu testte bayrak kaldırıldıktan sonra gerçek `tabs.audible === true` ve sekme `muted === false` doğrulandı.

- Kullanıcının watch+playlist bağlantısı, playlist kataloğu, radyo, mix ve tek şarkı; gerçek `transition/fadeMs/pause` komutlarıyla çalıştı.
- En az 16 saniye boyunca çalma, 0.2 ses seviyesi ve mute=false korundu; eski zaman aşımındaki gecikmiş pause olmadı.
- Adres çubuğundan `list` silinse ve `getVideoData()` hata verse bile `getPlayerResponse()` ile parça onaylandı.
- DOM'un ilk elemanı boş video olduğunda doğru oynatıcı kullanıldı; asıl medya elementi değiştiğinde ses geri yüklendi. Video kimliği API'si yokken yeni yükleme/element + URL video kimliği + ilerleyen currentTime ile onaylandı.
- Gerçekte çalan ancak parça kimliği doğrulanamayan senaryoda 11 saniyelik gözlem zaman aşımı görünür tanı hatası üretti; parça duraklatılmadı ve ses korundu.
- Açık fade-pause, kullanıcı mute ayarı, iptalde pause/restore, yinelenen komutta yeniden yönlendirmeme ve kötü host reddi geçti.
- SPA geçişlerinde belge kimliği/navigasyon sayısı sabit kaldı, diğer sekmenin odağı korundu, dialog oluşmadı. Elle reload pozitif kontrolü gerçek beforeunload dialog'u oluşturdu.
- Rust regresyon testi, uzaktaki tek geçiş işlemi başarılı veya hatalı bittiğinde ek volume/play/pause çağrısı olmadığını doğruladı. Yeni protokol alanları ve eski bağlamların geriye uyumlu okunması test edildi.

Bu doğrulama canlı YouTube Music hesabı, abonelik veya macOS PWA DOM'u üzerinde yapılmadı. Kullanıcının Chrome profilinde Apple Events üzerinden JavaScript yürütme kapalı; bu güvenlik ayarı değiştirilmedi. Eklenti MAIN-world köprüsü bu ayara ve macOS arayüz diline ihtiyaç duymaz. Windows/Linux yerel paketleri ve Firefox çalışma testi bu düzeltmede çalıştırılmadı.

DMG: `src-tauri/target/release/bundle/dmg/Music Optimizer_0.1.4_aarch64.dmg`

SHA-256: `5d6090f8dd50e7a11a94705312036c50d61e473f5efcce3abd3d9307d2ec29a7`

---

# Önceki sürümlerin doğrulama kayıtları — 0.1.2 / 2026-09-06

| Kontrol | Sonuç |
|---|---|
| React/TypeScript üretim derlemesi | Başarılı |
| TypeScript/Vitest | 6 test başarılı |
| Rust birim ve servis testleri | 30 test başarılı |
| Playwright kullanıcı akışları / gerçek Chromium eklentisi | 8 test başarılı (7 arayüz + 1 eklenti) |
| Rustfmt / Prettier | Başarılı |
| macOS tüm target'lar için Clippy (`-D warnings`) | Başarılı |
| Windows x86_64 GNU adaptörü, çapraz check/Clippy | Başarılı |
| Linux x86_64 GNU adaptörü, çapraz check/Clippy | Başarılı |
| macOS aarch64 release build | Başarılı |
| Ad-hoc imzalı `.app` açılışı | 0.1.2, `/Applications/Music Optimizer.app` üzerinden açıldı; tek çalışan örnek doğrulandı |
| Kapalı köprüye yetkisiz istek | HTTP 401 |
| Eşleştirme anahtarı dosya izni | 0600 |
| `codesign --verify --deep --strict` | Başarılı |
| `hdiutil verify` | DMG checksum geçerli |

Eklenti testi gerçek Chromium uzantısını yükler; temizlenmiş URL ve Bearer başlığını doğrular. Hesap gerektirmeyen, yerelde karşılanan music.youtube.com test sayfasındaki gerçek HTMLAudioElement üzerinde play, pause, volume ve komut onayını sınar. Gerçek YouTube Music servisiyle oturum açma testi değildir.

Çapraz kontroller `--no-default-features` ile Rust çekirdeğini ve işletim sistemi adaptörünü doğrular. Windows/Linux masaüstü webview, kurulum paketi ve fiziksel medya oturumları bu Mac üzerinde çalıştırılmadı. Üç işletim sistemi için yerel paketleme GitHub Actions yapılandırması eklendi; uzak workflow burada tetiklenmedi.

Spotify OAuth canlı hesap, Premium/Developer uygulama erişimi, macOS kullanıcı TCC onayı ve Firefox gerçek tarayıcı kabul testi kullanıcı ortamında tamamlanmalıdır. Paketler ad-hoc imzalıdır; Apple Developer ID ve notarization kullanılmadı.

## Üretilen dosyalar

### 0.1.10 Spotify şarkıları ve masaüstü odak koruması

- `/Applications/Deskody.app` 0.1.10 kuruldu; tek çalışan örnek ve ayar/eşleştirme dosyalarının değişmediği doğrulandı. Önceki uygulama `.tools/installed-backups/20260909-215234/` altında. Ad-hoc app imzası ve `hdiutil verify` başarılı. DMG SHA-256: `33d6d9d8791f6f3aa164838cd2fa3328060d39ae5ed34523fd3e5f3a13c1e8b4`.
- TypeScript/Vite build, 10 Vitest ve 40 Rust testi başarılı. Mac Clippy `--all-targets -- -D warnings` ve Windows x86_64 GNU **desktop feature açık tam çapraz cargo check** başarılı. Windows üzerinde çalıştırma/kurulum testi değildir.
- Playwright ana uygulama/tray: 13 başarılı. Kullanıcının tam Spotify `track` paylaşım URL’si arayüzden kaydedilip yeniden açılarak doğrulandı; mevcut playlist ve YouTube Music testleri de geçti.
- `python3 scripts/test-native-spotify.py --live spotify:track:4LhgwcTWwJQc6DFTkLXVEc`: odak korumasının sınırları ve gözlemci temizliği, ardından gerçek Spotify masaüstünde normal ve başka sürecin gerçek tam ekran penceresiyle başarılı. Her iki canlı testte doğru track ID/playing=true, özgün ön uygulama ve Space korundu; kullanıcı tıklaması/üçüncü uygulama aktivasyonu yoktu. Bildirimler arasındaki en uzun Spotify ön-plan aralığı 3,5/3,7 ms idi. Bu ekran animasyonu süresi değildir ve sıfır görsel geçiş garantisi vermez.
- Canlı test Premium/Web API/Spotify Web kullanmadı. Başlangıçta duraklatılmış olan oynatıcı tekrar duraklatıldı. Eklenti kodu değiştirilmedi. [Araştırma ve üretim sınırları](SPOTIFY.md).

### 0.1.9 macOS sistem menüsü

- `/Applications/Deskody.app` 0.1.9 olarak kuruldu ve tek çalışan örnek doğrulandı. Ayar/eşleştirme dosyalarının hash’leri değişmedi. Önceki uygulama `.tools/installed-backups/20260907-143643/` altında. App imzası ve `hdiutil verify` başarılı; `Deskody_0.1.9_aarch64.dmg` SHA-256: `b61f2a483538fd45d10a46adfda6a2b2f10e2a31c4677a161be7be978079645b`.
- Windows `x86_64-pc-windows-gnu` için **varsayılan desktop feature açıkken tam `cargo check --offline` başarılı**: Tauri/WebView2/tray ve yeni koşullu panel oluşturma yolu dahil. Bu makinedeki yerel Rust sysroot, Zig C araçları ve gerçek x86_64 COFF üreten Zig RC komut adaptörü kullanıldı; kaynak derleme adımı atlanmadı. Windows üzerinde çalıştırma, `.exe` linkleme/kurulum ve fiziksel tray/medya davranışı bu kontrolde test edilmedi; mevcut Windows CI yapılandırması burada tetiklenmedi.
- `python3 scripts/test-native-menu.py`: gerçek NSStatusItem/NSMenu, normal Space ve başka sürecin gerçek tam ekran Space’inde başarılı. Menü penceresinin görünürlüğü/aktif Space’i, sistem menü çubuğu görünürlüğü, status simgesinin native highlight durumu, dış uygulamanın frontmost kalması ve test sonunda hâlâ tam ekranda kalması doğrulandı.
- Gerçek NSSwitch/NSButton `performClick` ile akış kapatma, kural kapatma, pause, async worker sonucu menü tracking loop’u içindeyken UI güncellenmesi, başarısız kayıtta anahtarın geri alınması/hata gösterimi ve Escape ile kapanma doğrulandı. Bu testte servis callback’i kontrollü fixture’dır; Rust worker’ın kalıcı kayıt davranışı 38 çekirdek testiyle ayrıca doğrulanır.
- `npm run check`: TypeScript/Vite + 8 Vitest başarılı. macOS Clippy ve Objective-C derleme kontrolü başarılı. Test ekran görüntüleri `/tmp/deskody-native-menu.png` ve `/tmp/deskody-native-menu-fullscreen.png`: NSView cache görüntüsü metin/kontrol yerleşimini gösterir; WindowServer’ın cam arka plan kompozitini içermez. Cam, sistem renkleri ve saydamlık macOS’un gerçek NSMenu görünümüne bırakılır.
- Kullanıcının Bluetooth/Control Center modülünün özel implementation’ı kopyalanmaz; public NSMenu/NSSwitch/SF Symbols kullanılır. Bu Mac’te native menü davranışı test edildi; tüm eski macOS sürümleri ve fiziksel çok monitör düzenleri ayrıca çalıştırılmadı.

### 0.1.8 yerel macOS paneli

- `/Applications/Deskody.app` 0.1.8 olarak kuruldu, tek çalışan örnek doğrulandı. Önceki paket `.tools/installed-backups/20260907-141053/` altında. Ayar/eşleştirme dosyalarının hash’leri değişmedi. App imzası ve DMG checksum doğrulaması başarılı; DMG SHA-256: `ca4df441cb454dbd59c75ee9372a1b929e3665e8b82a44a2262a07526645a761`.
- Ortam: macOS 26.6.2 (25G83), Apple Silicon. `python3 scripts/test-native-panel.py` gerçek AppKit/NSPanel/WKWebView ile hem mevcut Space’te hem **ayrı bir sürecin gerçek tam ekran Space’inde** başarılı. Testler Accessibility izni istemeden kendi pencerelerini kullanır.
- Doğrulananlar: gerçek nonactivating NSPanel; fullScreenAuxiliary ve macOS 13+ canJoinAllApplications; panelin aktif Space’te görünmesi; arka uygulamanın frontmost kalması; dış uygulamanın test sonunda hâlâ tam ekranda ve aktif Space’te olması; kaynak pencerenin gizli kalması; WebKit’in görünür/odaklı kalması ve önceden kayıtlı script-message IPC handler’ının çalışması; Escape, ekran/Space bildirimiyle kapanma; monitor temizliği ve aç/kapat debounce; kapatmada webview’ın kaynak pencereye geri alınması.
- `npm run check`: TypeScript/Vite + 8 Vitest başarılı. Rust: 38 test başarılı. Ana pencere/panel Playwright: 12 başarılı. Clippy `--all-targets -- -D warnings` başarılı. Objective-C macOS 12 deployment target ile `-Wall -Wextra -Werror` derleme kontrolü başarılı.
- UI testindeki tam ekran host, VS Code yerine kontrollü bir AppKit test uygulamasıdır; kullanıcı hesabına veya müziğine müdahale etmez. WebKit handler testi native host entegrasyonunu, Playwright taklit IPC testi React komutlarını doğrular. Fiziksel çok monitör ve Stage Manager yerleşimi, macOS 12/13 üzerinde çalışma ve Windows/Linux masaüstü bu ortamda ayrıca çalıştırılmadı. Sürüm uyumluluğu Apple’ın belgelenmiş API’leri ve runtime sürüm kontrolüyle sağlanır; bütün macOS konfigürasyonlarında yüzde yüz test edilmişlik iddiası yoktur.

### 0.1.7 hızlı kontrol paneli

- `npm run check`: TypeScript/Vite build ve 8 Vitest testi başarılı.
- Rust çekirdek/worker testleri: 38 başarılı. Yeni testler aynı anda gelen hızlı değişikliklerin birbiriyle ayar kaybetmemesini, silinen kural kimliğinin reddini, atomik kalıcı kaydı, panelde son dış bağlamın korunmasını, ilgisiz kural anahtarında playlist’in yeniden başlamamasını ve elle duraklatmanın korunmasını kapsar.
- Playwright ana uygulama + panel: 12 başarılı. Panel testleri açıkça taklit edilmiş Tauri IPC üzerinde anahtar payload’larını, başarısız kayıtta durumun korunmasını, oynat/duraklat/otomasyona dön komutlarını, ayrı aç düğmesini, Escape’i, gelen status eşzamanlamasını ve 100 kurallı dar pencerenin kaydırmasını doğrular. Ekran görüntüsü: `test-results/tray-panel.png`.
- macOS desktop bütün hedefler Clippy (`-D warnings`) başarılı; aarch64 `.app` ve `.dmg` üretildi. Eklenti bu sürümde değişmedi; medya servisine karşı canlı çalma testi yapılmadı.
- `/Applications/Deskody.app` 0.1.7 olarak güncellendi ve tek çalışan örnek doğrulandı. Önceki paket `.tools/installed-backups/20260907-113719/` altına yedeklendi. Kurallar ve eşleştirme dosyalarının içerik hash’leri kurulum öncesi/sonrası aynı. `codesign --verify --deep --strict` ve `hdiutil verify` başarılı. DMG SHA-256: `e7c0a6d76abfffd3987cd30a92e59c95e1b71a2bd1818776de8b62605656c08e`.
- Gerçek macOS tray tıklaması/blur ve çok monitör/tam ekran davranışı otomatik doğrulanamadı: kontrol sürecinde `AXIsProcessTrusted()` false. Windows/Linux native popup testleri bu Mac üzerinde çalıştırılmadı. Web testleri gerçek işletim sistemi odağı testinin yerine geçmez.

- `src-tauri/target/release/bundle/macos/Deskody.app` — 0.1.8
- `src-tauri/target/release/bundle/dmg/Deskody_0.1.8_aarch64.dmg`
- `dist-extensions/chromium/` ve `dist-extensions/firefox/`

## 0.1.1 kural düzeltmesi

- Bu Mac'teki gerçek uygulama `Code` / `com.microsoft.VSCode` olarak doğrulandı. Bu adlar artık `Visual Studio Code` koşuluyla eşleşiyor; aynı anda eşleşen Linux `code` çalma kuralı, VS Code duraklatma kuralını geçemiyor.
- Çalışan worker, gerçek ayar deposu ve komut kuyruğu üzerinden yapılan testlerde seçili oynatıcıya pause/play/liste komutlarının ulaştığı doğrulandı. Yerel oynatıcı bu testlerde kayıt tutan bir test adaptörüdür; canlı Spotify hesabında müzik çalınmadı.
- Servis testleri: VS Code pause → Terminal play → video pause; listeyi her taramada yeniden açmama; kuralı kaydedince yeniden başlatmadan uygulama; PDF kuralında YouTube Music oynatıcısı yeniden bağlanınca hata durumundan çıkma.
- Playwright: Kuralı uygula ile doğrudan kalıcı kayıt, kalıcı silme, başka kaynakta Spotify alanına yazma, başarısız kayıtta formun korunması.
- Eklenti testi geçici kopyada rastgele yerel port kullanır; çalışan kullanıcının 43827 portundaki köprüsünü etkilemez. Üretim eklentisinin adresi değişmedi; yeniden kurmak gerekmez.
- Yerinde güncellemede eski uygulama `.tools/installed-backups/20260905-235115/` altına taşındı; ayar ve eşleştirme dosyalarının byte içeriğinin değişmediği doğrulandı.
- Windows/Linux çapraz adaptör kontrolleri önceki 0.1.0 temel sürümüne aittir; bu düzeltmedeki ortak motor/servis değişiklikleri macOS üzerinde doğrulandı.

## 0.1.2 YouTube Music hedef desteği

- Kullanıcının tam `watch?v=LkoXilp7FPY&list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg` bağlantısı Rust, frontend, kural kaydı ve gerçek Chromium eklentisi testlerinde kullanıldı.
- Şarkı, playlist sayfası, şarkı+playlist, radyo (`start_radio=1`) ve mix hedeflerinde navigasyon ve oynatma onayı doğrulandı. Liste sayfasından ilk şarkıya geçiş, tekrar gönderilen komutta kuyruğu başa sarmama, başka sekmenin odağını koruma ve ses düzeyini koruma da sınandı.
- Kötü niyetli host'a navigasyon reddi; açılış sürerken komut iptalinde pause ve sekme mute durumunun geri alınması doğrulandı.
- Playwright gerçek Chromium/content script ve HTMLAudioElement kullanır; YouTube Music yanıtı yerel fixture'dır. Canlı oturumdaki YouTube Music DOM'u, kişisel mix sırası, özel liste erişimi ve hesap/abonelik davranışları burada doğrulanmadı.
- Uygulama ve Chromium/Firefox eklenti klasörleri 0.1.2'ye güncellendi. Kurulu eklentinin tarayıcıdan yeniden yüklenmesi ve YouTube Music sayfasının yenilenmesi gerekir. Kullanıcı ayarları ve eşleştirme dosyaları korunarak `/Applications` sürümü güncellendi.

DMG SHA-256:

```text
ccf6c149353b42c655f4189994e2441ef39dcfb4c96e44e32298325d6898740d
```

## Eklenti 0.1.3 — “Leave app?” ve odak regresyonu

Masaüstü 0.1.2 ile uyumlu, yalnızca eklenti düzeltmesi. Chromium/Firefox paketleri 0.1.3 olarak üretildi ve kaynakla byte eşitliği doğrulandı. Güncel manifestin MAIN-world `music-page.js` girdisi kontrol edildi.

Gerçek Chromium uzantısı + yerel SPA fixture testinde şarkı/liste/radyo/mix geçişleri sırasında HTTP belge navigasyonu sayısı artmadı, belge kimliği sabit kaldı, `beforeunload` sayacı sıfır ve dialog listesi boş kaldı. Odak diğer sekmede korundu. Tekrarlanan komutlar SPA yönlendirmesini yeniden başlatmadı. Yönlendirici bulunamadığında hata oluştu; tam sayfa navigasyonu yapılmadı. İptal sırasında duraklatma ve mute durumunu geri yükleme kontrolü geçti.

Pozitif kontrol olarak aynı fixture üzerinde en sonda elle reload denendiğinde gerçek Chromium `beforeunload` dialog'u oluştu ve test tarafından iptal edildi. Böylece uyarının test ortamında bastırılmadığı da doğrulandı. Test: `playwright test tests/extension.spec.ts` — başarılı.

Bu test canlı YouTube Music hesabı veya macOS PWA penceresi üzerinde yapılmadı. Önceki Rust/UI test sonuçları masaüstü 0.1.2 temel sürümüne aittir. Eklenti yeniden yüklendikten sonra açık YouTube Music sayfası bir kez yenilenmelidir; yeni MAIN-world köprüsü bu sırada yüklenir.
