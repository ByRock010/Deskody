# Suggested songs in the notch

**Intent.** The owner usually picks songs from the home page. A few suggestions should be visible as
soon as the notch opens, without a click, for YouTube Music and Spotify.

**Rules**

- The notch keeps its size. Covers use the free space right of the title: three to five, depending
  on the length of the title. Further ones are reached by scrolling sideways.
- Only covers. Pointing at one shows its title and artist in place of the current song's.
- A click plays the song like a search result. The context menu also adds it to the queue.
- Suggestions are read while the notch is closed and renewed after half an hour, so they never
  change under the pointer. A failure shows nothing. Nothing is written to disk.

**Sources**

- YouTube Music: the first shelf of songs on the home page ("Quick picks" when signed in).
- Spotify: the songs of the user's own Daily Mixes, taken in turns. `spotify_cli history` and
  `taste` were considered, but failed on the owner's account, and history is not a suggestion.

**Approaches**

- Covers beside the title (chosen): nothing grows and nothing has to be opened.
- Four rows with titles below the player: easier to read, but the notch grows. Declined by the owner.
- A third drawer button: needs a click every time.

**Left out.** The other shelves of the home page, and the Spotify Web API, Windows and Linux.

**Review focus.** Long titles; an old extension; a signed-out page; a player that changes while
suggestions are on their way; fewer than three suggestions; a song without a cover.
