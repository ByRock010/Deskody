# The main window as a tuning dial

**Intent.** The window looked generated: every fact in the same outlined card, icons in tinted squares,
statistics nobody needs, and hardly a cover or an application in sight. It should look like a premium music
application and show what Deskody does. The owner chose the dial out of three drawn directions on 2027-01-01.

**Not touched:** the notch, the menu-bar panel, how rules are decided, what is saved about listening.

## Look

- Green stays. The ground moves from near-black to the icon's own deep green (`#22382a` in the middle,
  `#182a1e`, `#111d15` at the edge). Sage `#c2eaa4` means "playing", "on" or the one main action, nothing else.
  Text `#edf3e8`, quiet text `#9db09c`.
- No panels, outlines, tinted icon squares, badges in capitals or statistics. Space and type group things.
- System font. Titles use its wide cut (`font-stretch: 122%`, checked in WebKit on macOS 27); where a system
  has none they stay normal width.
- On macOS the title bar is transparent and the content reaches the top; the bar stays draggable. Windows and
  Linux keep their own title bar.
- No sidebar. Four words at the top: Now, Rules, History, Settings; the automation switch at the right.

## Now

- The cover is a disc in the middle. The ring around it is the track's position and can be dragged and used
  with the arrow keys, as the slider today.
- Applications with an enabled rule stand around it like stations. The needle points at the rule in force, and
  the ticks beside it rise like the bars of the logo.
- Below: title, artist, previous, play, next, and one line that says why this plays.
- Up to nine stations the needle moves. With more, the needle stays on top and the dial turns; the outer ones
  fade. Scrolling and the arrow keys reach the rest.
- A rule for several applications has a station for its first one. Websites and files get a plain sign.
- A click on a station shows its music, with Edit. It starts nothing and opens no application.
- States: no rule for this application (needle dims, "Add a rule" for it), automation off, no player (the
  logo's bars at rest and what to open), no rules yet (one button), paused by hand (with the way back),
  another sound playing (with "continue this time"), errors and updates in one line below the top bar.
- At 760 × 600 the dial shrinks as a whole; text keeps a readable size.

## Rules, History, Settings

- A rule is a sentence, "When Cursor opens, Gece Vardiyası", beside the application's icon and the cover.
  A click edits it, the switch stays. Order shows priority; the number moves to the editor.
- Search, import and export stay, as quiet words. The protection against other sound is one line at the end.
  "Rule status" becomes "Why did it not play?", closed until asked for, with the refresh button.
- History shows the same pairs with the time.
- Settings have an index at the left and one section at a time, without boxes. No setting is lost. At narrow
  widths the index becomes a row above.
- The rule editor and the introduction take the same colours, type and controls; their steps do not change.

## Data

- **Icons:** macOS gives an installed application's icon by its identifier, as a small PNG, kept in memory.
  Windows and Linux, and applications that are gone, show the first letter.
- **Covers:** kept as files in the application's own folder, under a hash of the music's address, at most
  256 KB each and removed with the last rule that uses them. They come from the search result when music is
  chosen, or from the player while the rule's own music plays. No new network address, nothing in the
  settings or in exported rules. Until one is known, the disc shows the logo's bars.

## Icon

Five bars and green stay. The ring and the inner circle go, because they vanish at small sizes; the bars get
wider; the outer size follows macOS, where today's is larger than its neighbours. The notch's and menu bar's
own signs stay.

## Approaches

- **Dial (chosen):** shows applications and music as one thing and resembles no other player. More drawing,
  and states for many and for no rules.
- **Shelf of covers:** beautiful with covers, empty for the many rules without chosen music.
- **Large cover beside a list:** least work, but close to Apple Music.

## Review focus

Keyboard and VoiceOver on stations and ring; reduced motion (the needle jumps); long titles and English; 100
rules; two rules for one application; an uninstalled application; dragging the window by the top bar without
blocking its buttons; idle processor use, since nothing may move while nothing changes.

## Order of work

1. Colours, type, top bar and window frame. 2. Icons and covers. 3. The dial with all states. 4. Rules,
History, Settings. 5. Editor and introduction. 6. Icon. Then the full tests, and a build the owner tries
before anything is committed or released as 0.1.27.
