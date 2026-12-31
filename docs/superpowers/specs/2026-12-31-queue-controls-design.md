# Queue controls in up next: design and plan

Approved by the owner on 2026-12-31.

**Intent.** Up next only shows songs. It should do what YouTube Music's own queue does: reorder by
dragging, jump to a song, move a song right after the current one, and remove a song.

**Not included.** Starting a radio, saving the queue as a playlist, the autoplay switch, likes from a
row. Players without a readable queue (Spotify Web API, Windows, Linux) stay as they are.

**Approaches**

- YouTube Music: change the page's queue through its store and its own `selectQueueItem` and
  `removeItem` (chosen), or press the buttons in its menus. The menus need the page to be visible,
  depend on its layout and have no "move to this place".
- Spotify: `spotify_cli queue move` and `queue remove`. There is no jump: move the song to the front
  and go to the next one, so skipped songs stay. Pressing next several times would play a bit of each.

**Rules**

- A song is named by its place in the queue (`entry`: the page's queue item ID, Spotify's `uid`),
  never by its position or link: the same song can be queued twice and the queue moves on meanwhile.
- A move names the entry it goes after; none means right after the current song.
- Moving a YouTube Music suggestion puts it into the queue, with the suggestions above its new place.
- Every change is read back. On failure the list returns to its earlier order and the error is shown.
- Moving and removing never touch playback or the rule. Jumping counts as a skip.
- An older extension or desktop version must keep working: `entry` is sent only when asked for.

**Tasks**

1. `music-page.js`, `music.js`, manifest: `entries` for `upcoming`; `queuePlay`, `queueMove`,
   `queueRemove`. Tests in `music-page.test.js`; try the calls on the real signed-out page.
2. `model.rs`, `runtime.rs`, `platform/`, `browser.rs`, `spotify*.rs`, `desktop.rs`:
   `Service::edit_queue(QueueEditRequest)`, notch action `queueEdit`. Rust tests.
3. `notch_drawer.m`, `notch.m`: hover buttons, click, drag with edge scrolling, context menu,
   accessibility actions. `tests/native-notch.m --drawer`.
4. Translations, README (both), AGENTS.md, docs.

**Review focus.** The song changes during a drag; the same song twice; dropping in the same place; an
ad playing during a jump; an old extension.
