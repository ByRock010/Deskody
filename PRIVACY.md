# Deskody privacy policy

**English** | [Türkçe](PRIVACY.tr.md)

Effective 31 December 2026. This policy covers the Deskody desktop app and the browser extension
Deskody Bridge.

**In short:** Deskody has no server, account, advertising or analytics. The extension talks only to the
Deskody app on your own computer. The developer receives none of your data.

## Deskody Bridge (browser extension)

The extension shares nothing until you agree on its settings page by adding the pairing key of your
Deskody app. After that it handles the following:

| Data | Why |
| --- | --- |
| Address and title of the tab you are using in the browser window in front. Everything after “?” or “#”, and any user name or password in the address, is removed first. For a local file this is its path. | Your music rules can follow a website or document. |
| Whether another tab is playing sound | Deskody can pause your music meanwhile. |
| What plays in your YouTube Music tab: title, artist, cover address, position, volume, like, repeat and shuffle | To show and control the player. |
| Your YouTube Music queue, playlists, home page suggestions and lyrics, when you open that part of Deskody | To show them and carry out what you choose there. |
| The pairing key | To make sure that the extension and the app are yours. |

- **Where it goes:** only to the Deskody app on the same computer, at `127.0.0.1:43827`. This connection
  does not leave your computer. The extension sends the key and your data only after the app has proved
  that it knows the key.
- **What is never shared:** incognito tabs, your browsing history, the content of other pages, cookies,
  passwords.
- **What is stored:** the pairing key stays in the extension's storage in your browser. The state of the
  connection and of the last command is kept until the browser closes. Tab addresses and titles are not
  stored.
- **YouTube Music:** when you use a button in Deskody, the extension carries it out in your open YouTube
  Music tab. YouTube Music then receives the same kind of request as when you click there yourself.
- **Removing it:** uninstalling the extension deletes everything it stored. To stop sharing without
  uninstalling, turn off the browser bridge in Deskody or disable the extension.

### Limited use

The use of information received from Chrome APIs adheres to the
[Chrome Web Store User Data Policy](https://developer.chrome.com/docs/webstore/program-policies/limited-use),
including the Limited Use requirements. The data is used only for the features described here. It is not
sold, not used for advertising or credit decisions, not transferred to third parties and not read by
people.

## Deskody (desktop app)

**On your computer.** The app reads the name of the app in front and, if you allow it, the title, document
or tab address of its window, to apply your rules. This is kept in memory and not written to disk.
Your settings and rules, the covers of the music in your rules, the music you played from Deskody's
search, your Deskody favorites and the pairing key are stored in the app's settings folder. If you turn on the live notch bars, the app measures
the sound of your music player while they are shown; no sound is recorded or sent.

**On the internet.** The app contacts these services, which see your IP address as with any connection:

| Service | When | What is sent |
| --- | --- | --- |
| GitHub | Shortly after the start, every six hours and when you check for updates (macOS) | A request for the newest version |
| YouTube Music | When you search there in Deskody | Your search text and display language, without your account |
| Cover servers of YouTube and Spotify | When a cover is shown | The address of the cover |
| Spotify Web API | Only if you connect it in the settings | Your search and player commands, with your Spotify sign-in |

Your Spotify sign-in is stored in your system's credential store, such as the macOS Keychain. Your rules,
window titles and tab addresses are never sent to these services. Their own privacy policies apply to
them: [GitHub](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement),
[Google](https://policies.google.com/privacy), [Spotify](https://www.spotify.com/legal/privacy-policy/).

**Removing it.** Disconnect Spotify in the settings, delete the app and its settings folder
(`~/Library/Application Support/dev.musicoptimizer.desktop` on macOS).

## Changes and contact

Changes to this policy are published on this page with a new date; the
[history](https://github.com/ByRock010/Deskody/commits/main/PRIVACY.md) shows earlier versions. Ask questions in
[GitHub Issues](https://github.com/ByRock010/Deskody/issues). Issues are public, so do not post personal data
or your pairing key there.

Deskody is an independent project. It is not affiliated with Google, YouTube, Spotify or Apple.
