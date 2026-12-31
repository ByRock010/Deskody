// Runs in MAIN world: use YouTube Music's own SPA router. Never unload a page,
// click an external link, suppress beforeunload, or activate a tab/window.
(() => {
  const dispatched = new Map();
  const identities = new WeakMap();
  let nextIdentity = 0;
  let loadEpoch = 0;
  for (const type of ["loadstart", "emptied"])
    document.addEventListener(
      type,
      (event) => {
        if (event.target === media()) loadEpoch++;
      },
      true,
    );
  const player = () => document.querySelector("#movie_player");
  function media() {
    const candidates = [...document.querySelectorAll("video, audio")].filter(
      (e) => e.closest("#movie_player") || e.closest("ytmusic-player"),
    );
    const score = (e) =>
      (e.closest("#movie_player")
        ? 100
        : e.closest("ytmusic-player")
          ? 50
          : 0) +
      (e.classList.contains("html5-main-video") ? 25 : 0) +
      (e.readyState >= 2 ? 10 : 0) +
      (!e.paused && !e.ended ? 5 : 0);
    return candidates.sort((a, b) => score(b) - score(a))[0];
  }
  function read(method) {
    try {
      return player()?.[method]?.();
    } catch {
      return undefined;
    }
  }
  function transportButton(action) {
    // YouTube Music is replacing its player bar; both versions are in use.
    const button = document.querySelector(
      action === "next"
        ? "ytmusic-player-bar .next-button, .ytmusicPlayerControlsNextButton button"
        : "ytmusic-player-bar .previous-button, .ytmusicPlayerControlsPreviousButton button",
    );
    return button &&
      !button.disabled &&
      !button.hasAttribute("disabled") &&
      button.getAttribute("aria-disabled") !== "true"
      ? button
      : null;
  }
  // Signed out, the button would open a sign-in page instead.
  function likeButton() {
    if (globalThis.ytcfg?.get?.("LOGGED_IN") !== true) return null;
    return document.querySelector(
      "ytmusic-player-bar ytmusic-like-button-renderer .like button, ytmusic-miniplayer like-button-view-model button",
    );
  }
  function liked() {
    const pressed = likeButton()?.getAttribute("aria-pressed");
    return pressed === "true" ? true : pressed === "false" ? false : null;
  }
  // The page's own queue: what "Add to queue" in its menus changes.
  function queueStore() {
    const store = document.querySelector("ytmusic-player-queue")?.queue?.store
      ?.store;
    return typeof store?.getState === "function" &&
      typeof store.dispatch === "function" &&
      Array.isArray(store.getState()?.queue?.items)
      ? store
      : null;
  }
  const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
  // Read from the queue, whose values do not depend on the page's language.
  const repeatModes = { NONE: "off", ALL: "all", ONE: "one" };
  function modes() {
    const queue = queueStore()?.getState().queue;
    const known = queue?.items.length && modeButton("shuffle") && modeButton("repeat");
    return {
      shuffle:
        known && typeof queue.shuffleEnabled === "boolean" ? queue.shuffleEnabled : null,
      repeat: (known && repeatModes[queue.repeatMode]) || null,
    };
  }
  function modeButton(mode) {
    return document.querySelector(
      mode === "shuffle"
        ? "ytmusic-player-bar .shuffle button, .ytmusicPlayerControlsShuffleButton button"
        : "ytmusic-player-bar .repeat button, .ytmusicPlayerControlsRepeatButton button",
    );
  }
  async function setMode(mode, wanted) {
    const known = mode === "shuffle" ? [true, false] : Object.values(repeatModes);
    if (!known.includes(wanted) || modes()[mode] === null)
      throw new Error("Oynatıcı bu medya kontrolünü desteklemiyor");
    // The repeat button steps through its modes; two presses reach any of them.
    for (let press = 0; press < known.length && modes()[mode] !== wanted; press++) {
      const before = modes()[mode];
      modeButton(mode).click();
      for (let i = 0; i < 20 && modes()[mode] === before; i++) await wait(50);
      if (modes()[mode] === before) break;
    }
    if (modes()[mode] !== wanted)
      throw new Error("YouTube Music bu ayarı değiştirmedi; sayfayı yenileyin");
  }
  async function setLiked(request) {
    const state = snapshot();
    if (!state.videoId || state.videoId !== request.trackId || state.ad)
      throw new Error("Parça değişti; tekrar deneyin");
    if (typeof request.liked !== "boolean" || liked() === null)
      throw new Error("Beğenmek için YouTube Music’te oturum açın");
    if (liked() === request.liked) return;
    likeButton().click();
    for (let i = 0; i < 10; i++) {
      await wait(100);
      if (liked() === request.liked) return;
    }
    throw new Error("YouTube Music beğeniyi onaylamadı; tekrar deneyin");
  }
  // The page's own client signs its requests; Deskody never reads cookies or tokens.
  function client() {
    const manager = document.querySelector("ytmusic-app")?.networkManager;
    return typeof manager?.fetch === "function" ? manager : null;
  }
  function network() {
    return globalThis.ytcfg?.get?.("LOGGED_IN") === true ? client() : null;
  }
  async function ask(path, body) {
    const manager = network();
    if (!manager)
      throw new Error(
        "Listeye kaydetmek için YouTube Music’te oturum açıp sayfayı yenileyin",
      );
    try {
      return await manager.fetch(path, body);
    } catch {
      // It rejects with a response object, which says nothing to the user.
      throw new Error("YouTube Music listelere erişemedi; sayfayı yenileyin");
    }
  }
  function songToSave(id) {
    if (!/^[A-Za-z0-9_-]{11}$/.test(id || ""))
      throw new Error("Bu parça listeye kaydedilemiyor");
    return id;
  }
  const playlistId = (id) =>
    typeof id === "string" && /^[A-Za-z0-9_-]{2,256}$/.test(id);
  // The same request as "Save to playlist" in the page's menus.
  async function playlists(videoId) {
    const response = await ask("/playlist/get_add_to_playlist", {
      excludeWatchLater: true,
      videoIds: [videoId],
    });
    const found = new Map();
    let known = false;
    const visit = (value, depth) => {
      if (!value || typeof value !== "object" || depth > 12) return;
      if (value.addToPlaylistRenderer) known = true;
      const option = value.playlistAddToOptionRenderer;
      if (!option) {
        for (const child of Object.values(value)) visit(child, depth + 1);
        return;
      }
      const id =
        option.playlistId ||
        option.addToPlaylistServiceEndpoint?.playlistEditEndpoint?.playlistId;
      const title =
        option.title?.simpleText ||
        (option.title?.runs || []).map((run) => run.text).join("");
      // Liked music and saved episodes have their own controls.
      if (playlistId(id) && title && !["LM", "SE", "WL"].includes(id))
        found.set(id, {
          id,
          title: String(title).slice(0, 200),
          saved: option.containsSelectedVideos === "ALL",
        });
    };
    visit(response?.contents, 0);
    if (!known && !found.size)
      throw new Error("YouTube Music listeleri okunamadı; sayfayı yenileyin");
    return [...found.values()].slice(0, 200);
  }
  async function saveTo(videoId, id) {
    if (!playlistId(id)) throw new Error("Geçersiz müzik hedefi");
    const response = await ask("/browse/edit_playlist", {
      playlistId: id,
      actions: [{ action: "ACTION_ADD_VIDEO", addedVideoId: videoId }],
    });
    if (response?.status === "STATUS_SUCCEEDED") return;
    // For a song that is already there, the page would ask whether to add it twice.
    throw new Error(
      JSON.stringify(response || {}).includes("confirmDialog")
        ? "Bu şarkı zaten bu listede."
        : "YouTube Music şarkıyı listeye kaydetmedi; tekrar deneyin",
    );
  }
  // Every value stored under a key, at any depth.
  function pick(value, key, found = [], depth = 0) {
    if (!value || typeof value !== "object" || depth > 40) return found;
    if (value[key]) found.push(value[key]);
    else for (const child of Object.values(value)) pick(child, key, found, depth + 1);
    return found;
  }
  // The rows of one library page. It loads further rows while the user scrolls.
  async function libraryRows(browseId) {
    let response = await ask("/browse", { browseId });
    if (!pick(response, "gridRenderer").length && !pick(response, "messageRenderer").length)
      throw new Error("YouTube Music kitaplığı okunamadı; sayfayı yenileyin");
    const rows = pick(response, "musicTwoRowItemRenderer");
    for (let page = 1; page < 8; page++) {
      const continuation = pick(response, "nextContinuationData")[0]?.continuation;
      if (!continuation) break;
      response = await ask("/browse", { continuation });
      rows.push(...pick(response, "musicTwoRowItemRenderer"));
    }
    return rows;
  }
  const text = (value) => (value?.runs || []).map((run) => run.text).join("").trim();
  // The one closest to the size of a row's cover.
  const smallCover = (images) =>
    (images || [])
      .filter((image) => typeof image.url === "string" && image.url.length <= 512)
      .sort((a, b) => Math.abs((a.width || 0) - 96) - Math.abs((b.width || 0) - 96))[0]?.url;
  // A playlist or album. Artists, profiles and podcasts have no playlist to start.
  function savedItem(row) {
    const browse = String(row.navigationEndpoint?.browseEndpoint?.browseId || "");
    const album = browse.startsWith("MPREb_");
    const id = album
      ? pick([row.thumbnailOverlay, row.menu], "playlistId").find((list) => /^OLAK5uy_/.test(list))
      : browse.startsWith("VL")
        ? browse.slice(2)
        : null;
    const title = text(row.title);
    // Saved episodes are podcasts.
    if (!playlistId(id) || !title || id === "SE") return null;
    const details = text(row.subtitle).split("•").map((part) => part.trim()).filter(Boolean);
    // The mixed page and albums name their kind first.
    if (album || details.length > 2) details.shift();
    const artist = details.length > 1 ? details.shift() : "";
    const cover = smallCover(pick(row.thumbnailRenderer, "thumbnails")[0]);
    return {
      kind: album ? "album" : "playlist",
      title: title.slice(0, 120),
      artist: artist.slice(0, 120),
      detail: details.join(" · ").slice(0, 120),
      url: `https://music.youtube.com/playlist?list=${id}`,
      ...(cover ? { cover } : {}),
    };
  }
  // The library in its own order: recent activity first, then whatever that page left out.
  async function collection() {
    if (!network())
      throw new Error("Kitaplık için YouTube Music’te oturum açıp sayfayı yenileyin");
    const pages = await Promise.all(
      ["FEmusic_library_landing", "FEmusic_liked_playlists", "FEmusic_liked_albums"].map(libraryRows),
    );
    const found = new Map();
    for (const item of pages.flat().map(savedItem))
      if (item && !found.has(item.url)) found.set(item.url, item);
    return [...found.values()].slice(0, 200);
  }
  const song = (item) =>
    item?.playlistPanelVideoRenderer ||
    item?.playlistPanelVideoWrapperRenderer?.primaryRenderer?.playlistPanelVideoRenderer;
  // The page's own ID of a place in the queue. The same song can have several.
  function entryId(item) {
    const id = song(item)?.navigationEndpoint?.watchEndpoint?.index;
    return Number.isInteger(id) ? String(id) : "";
  }
  // The page keeps its automatic suggestions apart and moves each one into the queue when
  // it starts.
  function queueState() {
    const queue = queueStore()?.getState().queue;
    if (!queue?.items.length)
      throw new Error("Sıradakileri görmek için YouTube Music’te önce bir şarkı çalın");
    return {
      items: queue.items,
      suggestions: (queue.autoplay !== false && queue.automixItems) || [],
      current: Number.isInteger(queue.selectedItemIndex)
        ? queue.selectedItemIndex
        : queue.items.findIndex((item) => song(item)?.selected),
    };
  }
  // What plays after the current song. Older desktop versions refuse the entry IDs.
  function upcoming(entries) {
    const { items, suggestions, current } = queueState();
    return [...items.slice(current + 1), ...suggestions]
      .map((item) => ({ row: song(item), entry: entryId(item) }))
      .filter(({ row }) => /^[A-Za-z0-9_-]{11}$/.test(row?.videoId || "") && text(row.title))
      .slice(0, 50)
      .map(({ row, entry }) => {
        const cover = smallCover(row.thumbnail?.thumbnails);
        return {
          kind: "track",
          title: text(row.title).slice(0, 120),
          artist: text(row.shortBylineText).slice(0, 120),
          url: `https://music.youtube.com/watch?v=${row.videoId}`,
          ...(cover ? { cover } : {}),
          ...(entries && entry ? { entry } : {}),
        };
      });
  }
  const indexOf = (items, entry) => items.findIndex((item) => entryId(item) === entry);
  // A place after the current song, among the suggestions or before them.
  function findUpcoming(entry) {
    const { items, suggestions, current } = queueState();
    const index = entry ? indexOf(items, entry) : -1;
    const suggestion = entry && index < 0 ? indexOf(suggestions, entry) : -1;
    if (index <= current && suggestion < 0)
      throw new Error("Sıra değişti; tekrar deneyin");
    return { index, suggestion };
  }
  const unchanged = () =>
    new Error("YouTube Music sırayı değiştirmedi; sayfayı yenileyin");
  // Like the page: suggestions join the end of the queue, which then stays as the user left it.
  function promote(items) {
    if (items.length)
      queueStore().dispatch({ type: "SHIFT_AUTOPLAY_ITEMS", payload: items });
  }
  function keepOrder() {
    const store = queueStore();
    // Otherwise the page may replace what follows when the user skips a song.
    if (store.getState().queue.isRaarEnabled === true)
      store.dispatch({ type: "SET_IS_RAAR_ENABLED", payload: false });
  }
  // Places a song after another one, or right after the current one.
  function moveInQueue(entry, after) {
    if (entry === after) throw new Error("Geçersiz medya komutu");
    const { suggestion } = findUpcoming(entry);
    const { items: before, suggestions } = queueState();
    // Everything above the new place has to be in the queue as well, in the order shown.
    const above = after ? indexOf(suggestions, after) : -1;
    if (after && above < 0 && indexOf(before, after) < 0)
      throw new Error("Sıra değişti; tekrar deneyin");
    promote([
      ...suggestions.slice(0, above + 1).filter((item) => entryId(item) !== entry),
      ...suggestions.slice(suggestion, suggestion < 0 ? 0 : suggestion + 1),
    ]);
    const { items, current } = queueState();
    const from = indexOf(items, entry);
    const anchor = after ? indexOf(items, after) : current;
    if (from <= current || anchor < 0) throw unchanged();
    // The song it goes after may have started or finished meanwhile.
    const place = Math.max(anchor, current) + 1;
    const to = from < place ? place - 1 : place;
    if (from !== to)
      queueStore().dispatch({
        type: "MOVE_ITEM",
        payload: { fromIndex: from, toIndex: to },
      });
    if (indexOf(queueState().items, entry) !== to) throw unchanged();
    keepOrder();
  }
  function removeFromQueue(entry) {
    findUpcoming(entry);
    const queue = document.querySelector("ytmusic-player-queue").queue;
    if (typeof queue.removeItem !== "function") throw unchanged();
    queue.removeItem(entry);
    const { items, suggestions } = queueState();
    if (indexOf(items, entry) >= 0 || indexOf(suggestions, entry) >= 0) throw unchanged();
    keepOrder();
  }
  // The page's own jump. The songs in between stay where they are.
  async function playFromQueue(entry) {
    if (snapshot().ad) throw new Error("Reklam bitince tekrar deneyin");
    const { index, suggestion } = findUpcoming(entry);
    const queue = document.querySelector("ytmusic-player-queue").queue;
    if (typeof queue.selectQueueItem !== "function") throw unchanged();
    if (index < 0) promote([queueState().suggestions[suggestion]]);
    const { items } = queueState();
    const place = indexOf(items, entry);
    if (place < 0) throw unchanged();
    const epoch = loadEpoch;
    playbackError = null;
    queue.selectQueueItem(items[place]);
    const failed = new Error("YouTube Music bu şarkıya geçmedi; tekrar deneyin");
    for (let i = 0; i < 100; i++) {
      await wait(50);
      const state = snapshot();
      if (queueState().current !== place || loadEpoch === epoch || state.ready < 1) continue;
      if (state.playing) return;
      if (playbackError === "NotAllowedError") break;
      // A paused player may load the song without starting it.
      if (i % 10 === 9) control({ action: "play" });
    }
    throw failed;
  }
  // The home page as the user sees it. YouTube Music arranges it anew for every request, so
  // another copy would show other songs. The page keeps it while a song is open above it.
  let home = null;
  function shownHome() {
    const content = queueStore()?.getState().navigation?.mainContent;
    if (content?.endpoint?.data?.browseId === "FEmusic_home" && content.response)
      if (home?.page !== content.response) home = { page: content.response };
    // One that was only asked for has no counterpart on screen, and grows old.
    if (home?.askedAt && Date.now() - home.askedAt > 1800000) home = null;
    return home;
  }
  // Its songs from the top, wherever they are, twenty at a time. `more` goes on to the next
  // ones, unless the user has reloaded the page meanwhile; after the last it starts again.
  async function suggestions(more) {
    const unreadable = new Error("YouTube Music önerileri okunamadı; sayfayı yenileyin");
    const read = async (body) => {
      try {
        return await client().fetch("/browse", body);
      } catch {
        throw unreadable;
      }
    };
    const source =
      shownHome() ||
      (home = { page: await read({ browseId: "FEmusic_home" }), askedAt: Date.now() });
    const add = (response) => {
      for (const shelf of pick(response, "musicCarouselShelfRenderer"))
        for (const item of shelf.contents || []) {
          const song = suggestedSong(item);
          if (song && !source.songs.has(song.url)) source.songs.set(song.url, song);
        }
      source.next = pick(response, "nextContinuationData")[0]?.continuation;
    };
    const first = !source.songs;
    if (first) {
      source.songs = new Map();
      source.start = 0;
      add(source.page);
    }
    // The page loads its shelves a few at a time.
    const load = async (wanted) => {
      for (let part = 0; part < 4 && source.next && source.songs.size < wanted; part++)
        add(await read({ continuation: source.next }));
    };
    if (more && !first) {
      // Where the last answer ended: it may have been shorter than twenty.
      const start = source.end;
      await load(start + 10);
      source.start = start < source.songs.size ? start : 0;
    } else await load(source.start + 10);
    const songs = [...source.songs.values()].slice(source.start, source.start + 20);
    source.end = source.start + songs.length;
    return songs;
  }
  // A card or a row of the home page. Lists, albums and artists open a page of their own.
  function suggestedSong(item) {
    const row = item.musicResponsiveListItemRenderer;
    const card = item.musicTwoRowItemRenderer;
    const column = (index) =>
      row.flexColumns?.[index]?.musicResponsiveListItemFlexColumnRenderer?.text;
    const watch = card?.navigationEndpoint?.watchEndpoint;
    const id = row
      ? row.playlistItemData?.videoId || pick(row.overlay, "videoId")[0]
      : watch?.videoId;
    const title = text(row ? column(0) : card?.title);
    if (!/^[A-Za-z0-9_-]{11}$/.test(id || "") || !title) return null;
    const details = text(row ? column(1) : card.subtitle).split("•").map((part) => part.trim());
    // Cards of songs name their kind first; those of videos begin with the artist.
    const type = watch?.watchEndpointMusicSupportedConfigs?.watchEndpointMusicConfig?.musicVideoType;
    if (type === "MUSIC_VIDEO_TYPE_ATV" && details.length > 1) details.shift();
    const cover = smallCover(pick(row ? row.thumbnail : card.thumbnailRenderer, "thumbnails")[0]);
    return {
      kind: "track",
      title: title.slice(0, 120),
      // The number of plays or the album may follow.
      artist: details[0].slice(0, 120),
      url: `https://music.youtube.com/watch?v=${id}`,
      ...(cover ? { cover } : {}),
    };
  }
  // What the page shows under "Lyrics". It needs no account.
  async function lyrics(videoId) {
    if (!/^[A-Za-z0-9_-]{11}$/.test(videoId || ""))
      throw new Error("Bu parçanın sözleri açılamıyor");
    const unreadable = new Error("YouTube Music sözleri okunamadı; sayfayı yenileyin");
    const read = async (path, body) => {
      try {
        return await client().fetch(path, body);
      } catch {
        throw unreadable;
      }
    };
    const none = { text: "", source: "" };
    const tabs = pick(await read("/next", { videoId }), "tabRenderer");
    if (!tabs.length) throw unreadable;
    const id = (tab) => String(tab.endpoint?.browseEndpoint?.browseId || "");
    const tab = tabs.find((tab) => id(tab).startsWith("MPLYt"));
    if (!tab || tab.unselectable) return none;
    const page = await read("/browse", { browseId: id(tab) });
    const shelf = pick(page, "musicDescriptionShelfRenderer")[0];
    if (!shelf && !pick(page, "messageRenderer").length) throw unreadable;
    return shelf
      ? { text: text(shelf.description).slice(0, 20000), source: text(shelf.footer).slice(0, 200) }
      : none;
  }
  async function addToQueue(url) {
    const store = queueStore();
    if (!store?.getState().queue.items.length)
      throw new Error(
        "Sıraya eklemek için YouTube Music’te önce bir şarkı çalın",
      );
    const videoId = url.searchParams.get("v");
    const response = await fetch(
      "/youtubei/v1/music/get_queue?prettyPrint=false",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          context: globalThis.ytcfg?.get?.("INNERTUBE_CONTEXT"),
          ...(videoId
            ? { videoIds: [videoId] }
            : { playlistId: url.searchParams.get("list") }),
        }),
        signal: AbortSignal.timeout(6000),
      },
    );
    const items = response.ok
      ? ((await response.json()).queueDatas || [])
          .map((entry) => entry.content)
          .filter(Boolean)
      : [];
    if (!items.length) throw new Error("Bu müzik sıraya eklenemedi");
    // Read again after the request: the queue may have changed meanwhile.
    const { items: current, nextQueueItemId } = store.getState().queue;
    store.dispatch({
      type: "ADD_ITEMS",
      payload: {
        nextQueueItemId,
        index: current.length,
        items,
        shuffleEnabled: false,
        shouldAssignIds: true,
      },
    });
    if (store.getState().queue.items.length < current.length + items.length)
      throw new Error("YouTube Music şarkıyı sıraya almadı; sayfayı yenileyin");
  }
  function musicTarget(value) {
    const url = new URL(value);
    const v = url.searchParams.get("v");
    const list = url.searchParams.get("list");
    if (
      url.origin !== "https://music.youtube.com" ||
      url.username ||
      url.password ||
      !["/watch", "/playlist"].includes(url.pathname) ||
      (url.pathname === "/watch" && !/^[A-Za-z0-9_-]{11}$/.test(v || "")) ||
      (url.pathname === "/playlist" && !list) ||
      (list && !/^[A-Za-z0-9_-]{2,256}$/.test(list))
    )
      throw new Error("Geçersiz müzik hedefi");
    return url;
  }
  const positiveDuration = (value) =>
    typeof value === "number" &&
    Number.isFinite(value) &&
    value > 0 &&
    value <= 604800
      ? value
      : null;
  function snapshot() {
    // Remembered while the user looks at another page.
    shownHome();
    const element = media();
    if (element && !identities.has(element))
      identities.set(element, ++nextIdentity);
    // Read identity once. YTM's response, Media Session and raw media element can
    // belong to different tracks/timelines while loading, inserting ads or switching.
    const data = read("getVideoData");
    const response = read("getPlayerResponse");
    const details = response?.videoDetails;
    const videoId = data?.video_id || details?.videoId;
    const coherent = !(
      data?.video_id &&
      details?.videoId &&
      data.video_id !== details.videoId
    );
    const declared =
      coherent && details?.videoId === videoId
        ? positiveDuration(Number(details?.lengthSeconds))
        : null;
    const native = player();
    const usesPlayerTimeline =
      typeof native?.getDuration === "function" &&
      typeof native?.getCurrentTime === "function";
    const measuredDuration = usesPlayerTimeline
      ? read("getDuration")
      : element?.duration;
    const measuredTime = usesPlayerTimeline
      ? read("getCurrentTime")
      : element?.currentTime;
    const measured = positiveDuration(measuredDuration);
    const live =
      (data?.isLive === true || details?.isLiveContent === true) && !declared;
    const agrees =
      !declared || (measured !== null && Math.abs(measured - declared) <= 2);
    // Never borrow the old media duration while the new content API is still loading.
    // A trusted content length can still label the track, but no position/seek is
    // exposed until identity, duration and position describe the same content.
    const duration =
      coherent && !live
        ? agrees && measured !== null
          ? measured
          : declared
        : null;
    const validTime =
      coherent &&
      !live &&
      agrees &&
      measured !== null &&
      typeof measuredTime === "number" &&
      Number.isFinite(measuredTime) &&
      measuredTime >= 0 &&
      measuredTime <= duration + 0.5;
    const time = validTime ? Math.min(duration, measuredTime) : null;
    const progress = document.querySelector("ytmusic-player-bar #progress-bar");
    const barDuration = positiveDuration(Number(progress?.max));
    const barTime = Number(progress?.value);
    // The visible YTM total is separately rounded. Use it only when its clock and
    // length agree with this loaded content; never reuse the previous song's bar.
    const displayDuration =
      validTime &&
      barDuration !== null &&
      progress?.value != null &&
      Number.isFinite(barTime) &&
      Math.abs(barTime - time) <= 2 &&
      Math.abs(barDuration - duration) <= 3 &&
      (!declared || Math.abs(barDuration - declared) <= 2)
        ? barDuration
        : null;
    const ad = native?.classList.contains("ad-showing") || false;
    const canSeek =
      !ad &&
      validTime &&
      !!videoId &&
      (usesPlayerTimeline
        ? typeof native.seekTo === "function"
        : !!element?.seekable?.length);
    const metadata = navigator.mediaSession?.metadata;
    const images =
      (coherent ? details?.thumbnail?.thumbnails : null) ||
      metadata?.artwork ||
      [];
    const artwork =
      images.find((i) => /(?:256|300|512)/.test(i.sizes || "")) ||
      images.at(-1);
    const volume = read("getVolume");
    const playerState = read("getPlayerState");
    return {
      videoId: typeof videoId === "string" ? videoId : null,
      track: String(
        data?.title ||
          (coherent ? details?.title : "") ||
          metadata?.title ||
          "",
      ).slice(0, 1000),
      artist: String(
        data?.author ||
          (coherent ? details?.author : "") ||
          metadata?.artist ||
          "",
      ).slice(0, 1000),
      artwork: artwork?.src || artwork?.url || null,
      duration,
      displayDuration,
      time,
      sampledAt: Date.now() / 1000,
      canSeek,
      timelineSource: validTime
        ? usesPlayerTimeline
          ? "player"
          : "media"
        : null,
      canNext: !ad && !!transportButton("next"),
      canPrevious: !ad && !!transportButton("previous"),
      canQueue: !!videoId && !!queueStore()?.getState().queue.items.length,
      canSave: !ad && !!videoId && !!network(),
      ad,
      liked: ad || !videoId ? null : liked(),
      ...modes(),
      mediaKey: element ? identities.get(element) : null,
      loadEpoch,
      playing:
        playerState === 1
          ? true
          : [0, 2, 5].includes(playerState)
            ? false
            : element
              ? !element.paused && !element.ended
              : null,
      ready: element?.readyState ?? 0,
      volume: Number.isFinite(volume)
        ? volume / 100
        : (element?.volume ?? null),
      muted: read("isMuted") === true || element?.muted === true,
      playerState: playerState ?? null,
    };
  }
  function control(request) {
    const element = media();
    const native = player();
    if (!element) throw new Error("YouTube Music oynatıcısı hazır değil");
    if (request.action === "next" || request.action === "previous") {
      const button = transportButton(request.action);
      if (!button || player()?.classList.contains("ad-showing"))
        throw new Error("Oynatıcı bu medya kontrolünü desteklemiyor");
      button.click(); // In-page transport button; does not focus or navigate the browser window.
    } else if (request.action === "seek") {
      const state = snapshot();
      if (state.videoId !== request.trackId)
        throw new Error("Parça değişti; tekrar deneyin");
      if (
        !state.canSeek ||
        !Number.isFinite(request.position) ||
        request.position < 0 ||
        request.position >= state.duration
      )
        throw new Error("Bu parçada konum değiştirme desteklenmiyor");
      if (state.timelineSource === "player") {
        // The content timeline may differ from HTMLMediaElement.currentTime (ads,
        // stream offsets, stale media). Read and seek through the same player API.
        native.seekTo(request.position, true);
      } else {
        let seekable = false;
        for (let i = 0; i < element.seekable.length; i++)
          if (
            request.position >= element.seekable.start(i) &&
            request.position <= element.seekable.end(i)
          )
            seekable = true;
        if (!seekable)
          throw new Error("Bu parçada konum değiştirme desteklenmiyor");
        element.currentTime = request.position;
      }
    } else if (request.action === "volume" || request.action === "restore") {
      if (Number.isFinite(request.volume)) {
        const volume = Math.max(0, Math.min(1, request.volume));
        native?.setVolume?.(volume * 100);
        element.volume = volume;
      }
      if (typeof request.muted === "boolean") {
        if (request.muted) native?.mute?.();
        else native?.unMute?.();
        element.muted = request.muted;
      }
    } else if (request.action === "pause") {
      native?.pauseVideo?.();
      element.pause();
    } else if (request.action === "play") {
      native?.playVideo?.();
      // The promise can remain pending while buffering. A later snapshot confirms playback.
      element.play().catch((error) => {
        playbackError = error.name;
      });
    }
  }
  let playbackError = null;
  document.addEventListener("music-optimizer:page-request", (event) => {
    if (typeof event.detail !== "string" || event.detail.length > 4096) return;
    let request;
    try {
      request = JSON.parse(event.detail);
    } catch {
      return;
    }
    if (typeof request.id !== "string" || request.id.length > 80) return;
    const reply = (data) =>
      document.dispatchEvent(
        new CustomEvent("music-optimizer:page-reply", {
          detail: JSON.stringify({ ...data, id: request.id }),
        }),
      );
    try {
      const app = document.querySelector("ytmusic-app");
      if (request.action === "state") {
        reply({ ...snapshot(), playbackError });
        return;
      }
      if (
        [
          "play",
          "pause",
          "volume",
          "restore",
          "next",
          "previous",
          "seek",
        ].includes(request.action)
      ) {
        if (request.action === "play") playbackError = null;
        control(request);
        reply({ ok: true, ...snapshot() });
        return;
      }
      const slow = {
        queue: () => addToQueue(musicTarget(request.url)),
        like: () => setLiked(request),
        shuffle: () => setMode("shuffle", request.shuffle),
        repeat: () => setMode("repeat", request.repeat),
        playlists: async () => ({
          playlists: await playlists(songToSave(request.trackId)),
        }),
        save: () => saveTo(songToSave(request.trackId), request.playlist),
        collection: async () => ({ collection: await collection() }),
        upcoming: async () => ({ upcoming: upcoming(request.entries === true) }),
        queuePlay: () => playFromQueue(request.entry),
        queueMove: async () => moveInQueue(request.entry, request.after),
        queueRemove: async () => removeFromQueue(request.entry),
        suggestions: async () => ({ suggestions: await suggestions(request.more === true) }),
        lyrics: async () => ({ lyrics: await lyrics(request.trackId) }),
      };
      if (Object.hasOwn(slow, request.action)) {
        slow[request.action]().then(
          (result) => reply({ ok: true, ...result }),
          (error) => reply({ error: String(error.message || error) }),
        );
        return;
      }
      if (request.action !== "navigate" || !app)
        throw new Error(
          "YouTube Music sayfa içi yönlendirmesi hazır değil; sayfayı yenileyin.",
        );
      const url = musicTarget(request.url);
      const v = url.searchParams.get("v");
      const list = url.searchParams.get("list");
      if (
        typeof request.operation !== "string" ||
        request.operation.length > 80
      )
        throw new Error("Geçersiz müzik komutu");
      const key = `${request.operation}:${url.href}`;
      if (!dispatched.has(key)) {
        const watch = { videoId: v };
        if (list) watch.playlistId = list;
        if (url.searchParams.has("index"))
          watch.index = Number(url.searchParams.get("index"));
        if (url.searchParams.has("params"))
          watch.params = url.searchParams.get("params");
        if (url.searchParams.get("start_radio") === "1")
          watch.startRadio = true;
        const endpoint = {
          commandMetadata: {
            webCommandMetadata: { url: url.pathname + url.search },
          },
          ...(url.pathname === "/watch"
            ? { watchEndpoint: watch }
            : { browseEndpoint: { browseId: `VL${list}` } }),
        };
        dispatched.set(key, snapshot());
        if (dispatched.size > 16)
          dispatched.delete(dispatched.keys().next().value);
        app.dispatchEvent(
          new CustomEvent("yt-navigate", {
            detail: { endpoint },
            bubbles: true,
            composed: true,
          }),
        );
      }
      reply({ accepted: true, before: dispatched.get(key) });
    } catch (error) {
      reply({ error: String(error.message || error) });
    }
  });
})();
