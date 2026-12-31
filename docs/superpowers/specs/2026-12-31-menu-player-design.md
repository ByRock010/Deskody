# The notch's features in the menu-bar menu

**Intent.** What the notch offers should also be reachable from the menu-bar icon, also with the notch
turned off or on an external display. Approved by the owner on 2026-12-31.

**Rules**

- Order: header with search and library, flow control, player, suggestions, up next and lyrics, rules,
  the application's own entries. No entry of the old menu is lost.
- Up next, lyrics, search, library and the choice of a playlist take the place of the rules, one at a
  time. The button that opened one closes it, and the rules return.
- A page turns with a short animation of the height and a cross-fade, asked for after the first build.
- The views, commands and limits are the notch's. Live audio bars and the compact form stay there.
- System appearance, light and dark. Opening never activates Deskody or leaves the current Space.
- It closes like a menu: Escape, a click elsewhere, another application, another Space. Not while a
  song is dragged or a context menu is open.

**Approaches**

- An own panel below the status item (chosen): typing, dragging and context menus work. Opening,
  closing and the keyboard are ours to write. Deskody 0.1.8 had such a panel, whose trouble was that
  it activated the application; a nonactivating NSPanel, as the notch uses, does not.
- Staying with NSMenu: less work, but text fields and dragging are unreliable while a menu tracks.

**Review focus.** Fullscreen Spaces; a click on the icon while open; light appearance; small screens;
answers meant for the notch; a player that disappears while a page is open.
