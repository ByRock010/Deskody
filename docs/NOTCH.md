# Deskody Notch

macOS native hover media controls, implemented in `src-tauri/native/notch.m` and
`notch.h`. The menu-bar panel offers the same features
through the same views (`menu.m`). Windows/Linux do
not create a notch window; their existing quick panel is unchanged.

## Interaction and visual design

- A compact black silhouette joins the physical camera notch, with a small cover
  on the left and seven narrow, center-aligned bars on the right. The bars rest
  as dots and use a bright accent from the current cover. Deskody decodes a bounded
  thumbnail and samples its accent off the main thread. The visible artwork
  crossfades over 260 ms in either view. In the compact view the bar color changes
  with the cover. Reduce Motion makes both updates immediate.
  Brief artwork gaps hold the previous image and tint for up to five seconds across
  repeated track changes. The music note and neutral tint appear after that deadline.
  Neutral covers also use a neutral tint. Late results for superseded covers are ignored.
  By default, the bars animate with staggered peaks while playing.
  **Sync bars to music** drives their height with measured levels.
  `Show now playing when collapsed` defaults on. Turning it off hides both wings,
  restores the physical notch width and stops compact polling/decoration animation;
  hover-to-open remains available.
- Hover at the physical top edge or over the collapsed silhouette for 140 ms to expand.
  Explicit collapse stays closed until the pointer leaves and returns. Leaving its
  retention area starts a 380 ms close grace;
  returning cancels it. File dragging does not activate the collapsed notch. Seeking
  holds the panel open until mouse tracking completes. Seeking previews elapsed time
  continuously with a fixed total duration, then sends one command on release and
  retains its position until a fresh sample arrives (bounded to three seconds).
  The captured provider `displayDuration` labels the total when available; the precise
  `duration` still bounds the seek position. A provider label never extends the range.
- Expanded controls include artwork, title/artist/provider, timeline, previous/play/
  next, and while flow control is on a last row with the current rule, the pin and
  return-to-automation when manually paused.
- The header holds two buttons on each side of the camera: flow control and library, search and
  collapse. Each of the first three opens a page in place of the player and turns into an X that
  closes it again, so a page always closes where it was opened. The others switch pages directly.
- Original black silhouette, monochrome SF Symbols, restrained ambient shading,
  system typography and an interruptible, critically damped Core Animation path
  morph without overshoot (620 ms open / 520 ms close). Content and decorative wings
  crossfade in sequence, continuing from presentation values when interrupted.
  Expanded content adds 172 points below the camera header, 148 while flow control is off and
  the player offers neither its queue nor lyrics, and 38 more for an error,
  reduced from the initial 230-point layout. Reduce Motion
  removes morph/decorative animation. Media errors have a bounded two-line row.
- Covers of suggested songs fill the room right of the title: three to five, by the length of the
  title; the panel does not grow. Title and artist stand alone: the player's name is not shown.
  A small arrow above the last one refreshes them. See
  **Suggested songs**.
- The magnifying glass beside the collapse button opens music search. See below.
- The books beside flow control show the user's library. They are hidden unless the
  snapshot sets `hasCollection`. See **Library**.
- Ten-second skips sit on both sides of play. They use the same seek and position hold as the
  timeline and stop at its ends. Presses during a running seek add up, show at once and are
  sent as one further seek. They are disabled when the player cannot seek.
- A plus beside the heart saves the current song to a playlist. It is hidden unless
  `Player.canSave` is set. See **Save to a playlist**.
- A heart left of the transport likes the current song. It is hidden while the player gives
  no answer (`Player.liked` absent).
- Repeat and shuffle sit right of the transport. Each is hidden unless the player reports its
  state (`Player.repeat`, `Player.shuffle`) and is dimmed while off. Repeat steps through off,
  the whole list and one song; the last step needs `Player.canRepeatOne`.
- A pin at the end of the rule's row makes the current music the rule of the application in use. See
  **Always play this here**. The resume/stay-quiet button sits before it when it applies.
- `Settings → Deskody Notch` or the native menu's `Show notch` saves the preference
  immediately. Turning it off removes mouse monitors, the window and polling timers.

## Rules

The waveform button at the top left opens a page in place of the player, like the search. It is
filled while flow control is on, and its tooltip names the current rule.

- The page has flow control on top and every rule below, in the menu's order (`native/rules.h`):
  pause rules first, then by priority. Each row names what the rule applies to; the current one
  is marked. Four and a half rows are visible, the rest by scrolling.
- The whole row is the target; its `NSSwitch` only shows the state. VoiceOver sees one switch per row.
- The page takes no keyboard and closes when the pointer leaves, like the player. The notch
  always opens with the player.
- **Open Deskody** beside the heading opens the main window, where rules are edited.
- Rows send the same `enabled` and `rule` actions as the menu. A switch moves at once. Switches
  flipped while a command runs wait and follow it one by one. An error returns every unconfirmed
  switch to the committed settings and is shown above the rules.
- Hiding the notch, refreshing and quitting stay in the menu.

`native/notch_rules.m` draws the page; the host keeps the unconfirmed switches (`toggles`).

## Music search

The search replaces the player inside the expanded notch; the collapsed notch does not
change. An empty search lists recent music and favourites, or is a single field when there
are none. The panel grows only when results arrive: up to four and a half 36-point rows, the rest by scrolling. A row of
kinds appears below the field with the first query: **All**, **Songs**, **Videos**,
**Albums** and **Playlists**. Spotify offers no videos. Each request returns up to twelve.

**All** is the default. YouTube Music ranks every kind together, starting with its top
result, so uploads from YouTube appear as on its own search page. Spotify returns a group
per kind; its best groups come first and none is dropped entirely. Each result in this list
names its kind. Artists, profiles and podcasts are left out because they have no link that
Deskody can play.

- Typing at least two characters searches after 350 ms. Earlier results stay dimmed until
  the next ones arrive. Up/Down selects, Return plays, Tab and Shift-Tab change the kind,
  Escape clears the text and then returns to the player. Return never starts a result of an earlier query.
- It uses the committed player's catalogue, Spotify or YouTube Music. The snapshot names it
  in `searchSource`; without one there is no search button.
- A chosen result plays at once and the player returns. An error stays above the results.
- Pointing at a row shows a play symbol over its cover; keyboard selection only highlights it.
- If `Player.canQueue` is set, every row that can be queued shows a queue button. The current
  row also shows a star. Favourites keep their star. Shift-Return or Option-Return queues the selected row. Search stays open
  and the row shows a check mark. VoiceOver offers both as custom actions.
- Without a query, Tab switches between **Recently played** and **Favorites**. An empty list
  has no tab. Covers there come from searches of the current run; none are saved.
- Pointer exit does not close an open search. A click elsewhere, Escape, the header buttons
  or losing keyboard focus does.

`native/notch_search.m` draws the view and numbers each request. The host sends `search`
`{request, kind, query}` and `playTarget` (`{kind, title, artist, url}`) through the notch
callback, as well as `queue`, `favorite` and `clearRecents`. `desktop.rs`
answers searches with `deskody_notch_search`, first the text, then each cover. It shares
`search_catalogue`, its limits and the artwork allowlist with the main window. Replies with
an old request number are dropped. Searching never starts or changes playback.

`Service::play_target` validates the link against the committed source, then uses the same
background open command as rules. No player is activated. The chosen music stays for the
work rule in effect, including pause/resume and rule reevaluation. A different settled play
rule starts its own music, as does returning to automation. User pause rules still win.

`library.rs` keeps the lists in `music-library.json`: twelve recent items per service and at
most 100 favourites. A result enters the recent list only after the player accepted it. The
snapshot carries the lists of the committed source in `library`.

**Queue and likes.** `Service::queue` and `Service::like` never change what is playing, the
rule in effect or the manual choice. A like names the track it was meant for, so a track
change in between is refused. Support per player is listed in
[MEDIA-CONTROLS.md](MEDIA-CONTROLS.md).

**Up next and lyrics.** Up next begins the player's last row and lyrics end it, with equal widths.
The rule's name, resume and pin sit in the middle between them, or at the right end when the player
has no lyrics, as with Spotify. Each button opens its own content in a
drawer below the player, which stays usable, and closes it again; the other button switches. The
notch always opens with the player alone, so nothing is read until a button is pressed.
`native/notch_drawer.m` draws it. The host sends `upcoming` or `lyrics` (`request`, `playerId`,
`trackId`); `desktop.rs` answers through `deskody_notch_drawer`, covers last. An answer with an old
request number is dropped. The snapshot sets `hasUpcoming` and `hasLyrics`; without them the button
is hidden and an open drawer closes.

- Up next shows up to 50 songs, four and a half rows at a time. A song with an `entry` can be changed;
  without one (an older extension, or Spotify places that share a name) its row is only information.
  A click plays it, a drag moves it, and the row under the pointer shows play next, remove and a
  handle. The context menu and VoiceOver offer the same, with move up and down.
- The host sends `queueEdit` (`playerId`, `entry`, `edit`: `play`, `move` with `after`, or `remove`).
  The list shows a move or removal at once and is read again after the answer; a refused change
  returns to the earlier order with its error. `after` is the song above; without it the song plays next.
- During a drag or an open context menu (`holding`) the notch ignores the pointer leaving. The list
  scrolls near its edges, and a queue that arrives meanwhile waits for the drop. Closing the notch puts the song back.
- The list is read again when the song or shuffle changes and after the search
  or another page closes; the earlier list stays until the answer arrives.
- Lyrics scroll and name their source. Another song clears them at once. They do not follow the song
  line by line, because the page does not offer the times.

**Save to a playlist.** The search view also shows the playlists: the field filters them by name,
ignoring case and accents, and nothing is searched online. The host captures the player and track
when the plus is pressed and sends them with `playlists` (`request`) and `savePlaylist`
(`playlist`), so the next song starting meanwhile changes nothing. Playlists arrive through
`deskody_notch_search` with the request number. One that is known to hold the song has a check
mark and is not added to again. After saving, the player returns and names the playlist for eight
seconds, without Undo. Errors stay in the list. Creating playlists and removing songs are not offered.

**Library.** The search view also shows the playlists and albums saved at the committed service.
The host sends `collection` (`request`); `desktop.rs` answers through `deskody_notch_search` with
the text first, then up to 100 covers. **All** keeps the service's own order, and the kinds appear
only if the library holds both. The field filters by name and owner on this Mac. A row plays, queues
and becomes a favourite like a search result. `detail` (song count or year) is shown but never
stored. The view keeps the last library while Deskody runs, shows it at once and reads it again.
Nothing is written to disk. The button is hidden with the Spotify Web API, which has no library
scope. Code calls this feature *collection*, because `library` already names the recent and
favourite lists. Artists, profiles and podcasts are left out: they have no link Deskody can play.

**Suggested songs.** `hasSuggestions` offers them. The host sends `suggestions` (`request`,
`playerId`); `desktop.rs` answers through `deskody_notch_suggestions` with up to twenty songs, then
their covers. It asks for a new player at once and otherwise only while collapsed, when the last
answer is over half an hour old (ten minutes for the browser, which reads the page it shows); a
failure is retried after two minutes and never shown. What arrives while covers are on screen waits
for the next opening. The arrow sends `more`: the next songs of the same home page or Daily Mixes,
because reading those again would mostly give the same ones. They replace the covers at once, and a
failure is shown. Pointing at a cover shows its title
and artist in the labels of the current song. A click sends `playTarget`, the context menu and
VoiceOver also `queue`. Nothing is saved. `native/notch_suggestions.m` draws the covers.

**Always play this here.** `Status.keep` holds the music the pin would use: the result chosen
in the search if it is still in effect, otherwise the current track. It is absent when there is
no application or no usable link. `keep.rs` changes the application's own play rule or adds
one, and raises its priority above other play rules for that application. It refuses when a
pause rule or a more specific rule would still win. In a browser the rule covers the whole
application, not the site. `deskody_notch_kept` shows what was saved, with **Undo**, for eight
seconds. Undo is refused once the settings have changed again. The pin is hidden
while flow control is off, because its rule would do nothing.

**Keyboard focus.** The panel can become key only while search is open. It is nonactivating,
so the frontmost application and Space do not change. On close it calls `resignKeyWindow`,
after which WindowServer gives the keyboard back to the previous application. Ordering the
panel out would do the same but drop its overlay Space. If a Deskody window had the keyboard,
that window becomes key again. While it is key, the panel handles the editing shortcuts and
swallows Quit, Close, Hide, Minimize, New and Settings, which would otherwise act on Deskody
although another application looks active.

## Live audio

`notchLiveAudio` defaults off. On macOS 14.2+ the native host starts a private,
unmuted [Core Audio process tap](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps)
only during playback while the compact bars can animate. The app bundle includes
`NSAudioCaptureUsageDescription` for the system audio permission prompt. No
microphone, screen frames, files or network calls are involved. To retry after
a denial, grant Deskody system audio access in System Settings → Privacy & Security,
then turn live bars off and back on.

`native/notch_audio.m` matches the current player against committed settings.
Local Spotify and Apple Music use their own output processes. YouTube Music
requires a connected Bridge and an explicit `notchBrowser` choice (default null).
Supported choices are Chrome, Brave, Edge, Firefox, Chromium, Arc, Vivaldi and
Opera. The tap sees the selected browser's output, including shared tab audio.
A reported competing tab in the automation context suspends measurement. Missing
sources, remote Spotify Web API devices and unavailable audio leave the bars at
rest. There is no system-wide fallback.

A serial queue creates and disposes the tap and its private aggregate device.
The existing five-second compact timer checks for process, output or stream
changes. The audio callback filters each stereo channel into seven bands with
six crossovers from bass to treble. Only 12 ms RMS peaks are published through atomics.
AppKit reads them up to 60 times per second. Each bar shows how far its band departs
from its own recent average in decibels, scaled by the band's usual variation. The
average settles in about a second (0.8 s rising, 1.2 s falling). Absolute level only
raises the resting height, so quiet and loud passages remain distinguishable. A fixed
loudness curve pinned every bar near the top in dense, limited music. Sustained steady
sound rests around mid-height or lower. Attack is quick, with a slower release and a
gentler decay for late buffers. The history-relative scale is inspired by
[projectM's loudness tracking](https://github.com/projectM-visualizer/projectm/blob/master/src/libprojectM/Audio/Loudness.cpp).
No samples enter Rust, settings or IPC.
Expansion, pause, Reduce Motion, suspension and hiding the bars stop measurement.
This remains independent of interruption detection and media polling.

## AppKit integration

`NSPanel` is borderless/nonactivating, never becomes the main window and accepts the
keyboard only during a search.
It is never activated to handle media. Its collection behavior joins Spaces,
stays stationary and ignores window cycling. Fullscreen presentation is on
by default: `notchFullscreen` is true for new settings and when the field is missing; a stored
false stays. AppKit collection
behavior uses `FullScreenNone` to opt out of other apps' fullscreen Spaces and
`FullScreenAuxiliary` when enabled. On macOS 13+ `CanJoinAllApplications` retains
Stage Manager support. Its deployment-version guard uses `NSProcessInfo` rather
than Clang `@available`, avoiding an availability-runtime symbol that the Rust
release linker does not supply. Changing fullscreen eligibility recreates only the NSPanel,
retaining the content views and shared service state: WindowServer retains the old
eligibility when merely changing an existing panel's collection behavior.
Space changes keep the stationary panel ordered in and preserve its open or collapsed
shape in both fullscreen preference modes. Interaction and observation pause while
the panel is off the active Space and resume when it rejoins. Short rechecks allow
active-Space membership to settle. Display notifications with unchanged notch
geometry also preserve the shape. Sleep, display sleep and session suspension stop
observation. Wake recomputes geometry and restores the collapsed state.

With fullscreen enabled, Deskody also adds its panel to an app-owned WindowServer
overlay Space. The compositor draws this Space independently of the desktops sliding
past each other. The private SkyLight functions are resolved at runtime and panel
membership is verified. AppKit collection behavior remains the fallback when the
functions or membership are unavailable. The overlay's confirmed membership also
keeps hover, media observation and hit testing available when AppKit reports that the
panel is outside the current desktop or fullscreen Space. Disabling fullscreen
visibility, hiding the feature, sleeping or quitting releases the overlay Space.
WindowServer adds the panel to every desktop Space when it is first ordered in before
the app becomes an accessory, and again when its overlay is destroyed. Joining an
overlay does not clear those memberships, and the panel would slide with desktop
swipes. Deskody therefore removes them each time the panel joins an overlay Space.
Desktop-only mode relies on AppKit to exclude the panel from fullscreen Spaces.
The app-owned overlay technique is also described in the
[SketchyBar Spaces discussion](https://github.com/FelixKratz/SketchyBar/issues/594).

Public `NSScreen.safeAreaInsets` and `auxiliaryTopLeftArea` / `auxiliaryTopRightArea`
measure the camera area in points. Choose a notched display when connected; otherwise
use the first screen and a virtual top-center silhouette. Screen-parameter changes
recompute placement, including clamshell/display reconnection. One notch host is
shown, rather than putting overlays on every monitor.

On a display with a physical notch, the collapsed outline ends at the camera
safe-area edge, aligned to a backing pixel. Its shadow fades out when closing.
The expanded controls and the virtual notch retain their shadow.

The window keeps a fixed canvas so Core Animation can morph its shape without
resizing a WindowServer surface every frame. Collapsed mode ignores all mouse events.
The panel overrides frame constraining to meet `screen.frame`'s physical top edge
rather than the menu bar's visible-frame boundary. Hover uses inclusive top-edge
coordinates and revalidates the actual pointer/button state before opening; a pointer
on an adjacent display above the host does not trigger it.
Global and local **mouse-only** NSEvent monitors detect hover without keyboard hooks
or additional Accessibility/Input Monitoring prompts. Expanded mode enables mouse
input only while the pointer lies in the visible shape; elsewhere it passes clicks
through. The decorative compact NSView always returns nil from `hitTest:`: this
allows crossfading above controls without intercepting their clicks. It is hidden
when the collapsed indicator preference is off. All local monitors return events intact.
The menu-bar panel provides the alternative keyboard-accessible route to media controls.

## Runtime ownership

The host receives coalesced snapshot delivery on the AppKit main thread. Its callback
uses the same `Service` serial queue as the main UI and the menu-bar panel. Results return
only to the originating native surface, preventing a notch completion from clearing
an unrelated panel operation's busy state. Controls keep their look while a command is on
its way; a second command is ignored, and a seek follows once the first one ends. Only what
the player cannot do is dimmed. Seek captures player/track identity and
uses existing fresh validation. Notch clicks never introduce native global toggles,
player URL opening or a separate playlist owner.

`Settings.notchEnabled`, `Settings.notchNowPlaying` and `Settings.notchFullscreen` default to
true for new and legacy settings.
All notch quick changes, including `NotchLiveAudio` and `NotchBrowser`, are
presentation-only. They preserve cancellation generation, gate state, playback
ownership and unrelated unsaved main-window fields.

A visible compact indicator renews `ObserveCompact` every five seconds (12-second
lease); hiding it clears that lease in the worker and removes the native timer.
When automation is off, this polls media every three seconds so the compact cover
can follow playback. When automation is on, the faster configured poll is preserved.
Expanded controls renew the existing six-second fast lease and update position at
most one second apart. Only the expanded host runs a local progress timer; mouse
movement is event-driven. Artwork uses the existing bounded background cache. See
[MEDIA-CONTROLS.md](MEDIA-CONTROLS.md) for provider and artwork restrictions.

## Research and verification

Behavior inspiration: [Boring Notch](https://github.com/TheBoredTeam/boring.notch).
The two compact wings and fine waveform draw on iPhone's
[Dynamic Island compact presentation](https://developer.apple.com/design/human-interface-guidelines/live-activities#Compact).
The implementation here is original AppKit code and reuses Deskody's existing media
engine. Relevant Apple APIs:

- [Nonactivating panel](https://developer.apple.com/documentation/appkit/nswindow/stylemask-swift.struct/nonactivatingpanel)
- [Screen safe area](https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets)
- [Auxiliary camera-safe area](https://developer.apple.com/documentation/appkit/nsscreen/auxiliarytopleftarea-uglc)
- [Fullscreen and Stage Manager overlay participation](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/canjoinallapplications)
- [Physical-edge window placement](https://developer.apple.com/documentation/appkit/nswindow/constrainframerect(_:to:))
- [Fullscreen auxiliary windows](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/fullscreenauxiliary)
- [Mouse event monitors and their scope](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/MonitoringEvents/MonitoringEvents.html)
- [Reduce Motion](https://developer.apple.com/documentation/appkit/nsworkspace/accessibilitydisplayshouldreducemotion)

Run `python3 scripts/test-native-notch.py` in a logged-in macOS GUI session. It uses
fixture metadata and controlled pointer positions in a real native host, temporarily
moving/restoring the cursor, then repeats
in another process's fullscreen Space. It checks fullscreen exclusion,
turning it on and off without focus changes, exclusive overlay membership after re-enabling and
wake, panel and hover state across Space notifications,
top-edge hover at several synthetic display sizes and origins, hover/exit hysteresis, hit testing,
collapsed edge alignment, transport payloads, focus preservation, disabled capabilities, preference lifecycle,
suspension, Reduce Motion and teardown. Search steps cover focus and its release, request
order, mixed kinds, scrolling, errors and closing. Rules steps cover order, hit testing, several
switches in a row, a failed change and turning pages of equal height. It does not play music or change user settings.
Set `DESKODY_TEST_REQUIRE_OVERLAY=1` to also require the app-owned Space on a macOS
version with verified support for the WindowServer functions.
`tests/native-notch-audio.m` feeds synthetic tones, a dense limited mix and silence through the real
analyzer and substitutes a fixture for device access in the host. Live TCC grants,
protected media and device routing still require manual testing with a bundled app.
The test briefly creates a fullscreen fixture. Physical desktop swipes, display hot-plug,
system sleep, pointer-device latency and simultaneous third-party notch overlays still
need manual device acceptance. Do not run overlapping native GUI integration tests.
