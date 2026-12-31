import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import { describe, expect, it } from "vitest";

const source = readFileSync(
  new URL("./music-page.js", import.meta.url),
  "utf8",
);
const place = (item) => item.playlistPanelVideoRenderer?.navigationEndpoint?.watchEndpoint.index;
function fixture({
  queue = ["aaaaaaaaaaa"],
  signedIn = true,
  wiz = false,
} = {}) {
  const state = {
    id: "aaaaaaaaaaa",
    responseId: "aaaaaaaaaaa",
    duration: 158,
    declared: 158,
    time: 153,
    rawDuration: 238,
    rawTime: 32,
    paused: true,
    ad: false,
    ready: 4,
    barDuration: null,
    barTime: null,
  };
  const page = {
    items: queue.map((id) => ({ id })),
    liked: false,
    likes: true,
    repeat: "NONE",
    shuffle: false,
    queued: true,
    jumps: true,
    changes: [],
    requests: [],
    innertube: async (url, body) => {
      page.requests.push({ url, body });
      if (page.answer instanceof Error) throw page.answer;
      return typeof page.answer === "function" ? page.answer(body) : page.answer;
    },
    clicks: [],
  };
  const button = (name, extra = {}) => ({
    disabled: false,
    hasAttribute: () => false,
    getAttribute: () => null,
    click: () => page.clicks.push(name),
    ...extra,
  });
  // The page's own changes to its queue.
  const reduce = (type, payload) => {
    if (type === "MOVE_ITEM") {
      page.items = [...page.items];
      page.items.splice(payload.toIndex, 0, ...page.items.splice(payload.fromIndex, 1));
    } else if (type === "SHIFT_AUTOPLAY_ITEMS") {
      page.items = [...page.items, ...payload];
      page.queue.automixItems = page.queue.automixItems.filter((item) => !payload.includes(item));
    } else if (type === "SET_IS_RAAR_ENABLED") page.queue.isRaarEnabled = payload;
  };
  const queueElement = {
    removeItem: (entry) => {
      const others = (item) => String(place(item)) !== entry;
      page.items = page.items.filter(others);
      page.queue.automixItems = page.queue.automixItems.filter(others);
    },
    selectQueueItem: (item) => {
      if (!page.jumps) return;
      page.queue.selectedItemIndex = page.items.indexOf(item);
      state.id = state.responseId = item.playlistPanelVideoRenderer.videoId;
      document.dispatchEvent({ type: "loadstart", target: element });
    },
  };
  const store = {
    getState: () => ({ navigation: page.navigation, queue: { items: page.items, nextQueueItemId: 7, repeatMode: page.repeat, shuffleEnabled: page.shuffle, ...page.queue } }),
    dispatch: ({ type, payload }) => {
      page.dispatched = { type, ...payload };
      if (type !== "ADD_ITEMS") {
        page.changes.push(type);
        if (page.queued) reduce(type, payload);
        return;
      }
      if (page.queued)
        page.items = [
          ...page.items.slice(0, payload.index),
          ...payload.items,
          ...page.items.slice(payload.index),
        ];
    },
  };
  const elements = [
    [
      wiz
        ? "ytmusic-miniplayer like-button-view-model"
        : "ytmusic-like-button-renderer .like button",
      button("like", {
        getAttribute: () => String(page.liked),
        click: () => {
          page.clicks.push("like");
          if (page.likes) page.liked = !page.liked;
        },
      }),
    ],
    [
      wiz
        ? ".ytmusicPlayerControlsNextButton button"
        : "ytmusic-player-bar .next-button",
      button("next"),
    ],
    [
      wiz ? ".ytmusicPlayerControlsRepeatButton button" : "ytmusic-player-bar .repeat button",
      button("repeat", {
        click: () => {
          page.clicks.push("repeat");
          if (!page.stuck) page.repeat = { NONE: "ALL", ALL: "ONE", ONE: "NONE" }[page.repeat];
        },
      }),
    ],
    [
      wiz ? ".ytmusicPlayerControlsShuffleButton button" : "ytmusic-player-bar .shuffle button",
      button("shuffle", {
        click: () => {
          page.clicks.push("shuffle");
          if (!page.stuck) page.shuffle = !page.shuffle;
        },
      }),
    ],
  ];
  const seeks = [];
  const element = {
    get duration() {
      return state.rawDuration;
    },
    get currentTime() {
      return state.rawTime;
    },
    set currentTime(value) {
      state.rawTime = value;
    },
    get paused() {
      return state.paused;
    },
    ended: false,
    get readyState() {
      return state.ready;
    },
    volume: 0.6,
    muted: false,
    classList: { contains: (v) => v === "html5-main-video" },
    closest: (selector) => (selector === "#movie_player" ? player : null),
    seekable: { length: 1, start: () => 0, end: () => state.rawDuration },
    pause: () => {
      state.paused = true;
    },
    play: async () => {
      state.paused = false;
    },
  };
  const player = {
    classList: { contains: () => state.ad },
    getVideoData: () => ({
      video_id: state.id,
      title: state.id,
      author: "artist",
    }),
    getPlayerResponse: () => ({
      videoDetails: {
        videoId: state.responseId,
        lengthSeconds: String(state.declared),
      },
    }),
    getDuration: () => state.duration,
    getCurrentTime: () => state.time,
    seekTo: (position) => {
      seeks.push(position);
      state.time = position;
    },
    getPlayerState: () => (state.paused ? 2 : 1),
  };
  const listeners = new Map();
  const document = {
    querySelector: (selector) =>
      selector === "#movie_player"
        ? player
        : selector === "ytmusic-player-bar #progress-bar"
          ? { max: state.barDuration, value: state.barTime }
          : selector === "ytmusic-app"
            ? { networkManager: { fetch: page.innertube } }
            : selector === "ytmusic-player-queue"
              ? { queue: { ...queueElement, store: { store } } }
              : (elements.find(([part]) => selector.includes(part))?.[1] ??
                null),
    querySelectorAll: () => [element],
    addEventListener: (type, listener) => {
      if (!listeners.has(type)) listeners.set(type, []);
      listeners.get(type).push(listener);
    },
    dispatchEvent: (event) => {
      for (const listener of listeners.get(event.type) || []) listener(event);
    },
  };
  class CustomEvent {
    constructor(type, options) {
      this.type = type;
      this.detail = options.detail;
    }
  }
  runInNewContext(source, {
    document,
    CustomEvent,
    navigator: {
      mediaSession: { metadata: { title: "stale media session title" } },
    },
    URL,
    AbortSignal,
    setTimeout,
    ytcfg: {
      get: (key) =>
        key === "LOGGED_IN" ? signedIn : { client: { clientName: "fixture" } },
    },
    fetch: async (url, options) => {
      page.requests.push({ url, body: JSON.parse(options.body) });
      return {
        ok: true,
        json: async () => ({ queueDatas: [{ content: { id: "added" } }] }),
      };
    },
  });
  let result;
  document.addEventListener("music-optimizer:page-reply", (event) => {
    result = JSON.parse(event.detail);
  });
  function call(action = "state", extra = {}) {
    result = null;
    document.dispatchEvent(
      new CustomEvent("music-optimizer:page-request", {
        detail: JSON.stringify({ id: "fixture", action, ...extra }),
      }),
    );
    return result;
  }
  async function finish(action, extra) {
    call(action, extra);
    await expect.poll(() => result, { timeout: 3000 }).not.toBeNull();
    return result;
  }
  return { state, player, element, call, finish, seeks, page };
}

describe("YouTube Music content and media timelines", () => {
  it("keeps a 2:38 song on its content timeline when the underlying media says 3:58", () => {
    const { call } = fixture();
    const sample = call();
    expect(sample.duration).toBe(158);
    expect(sample.time).toBe(153);
    expect(sample.track).toBe("aaaaaaaaaaa");
  });
  it("seeks 2:34 in content seconds without seeking the unrelated raw timeline", () => {
    const { call, state, seeks, element } = fixture();
    const result = call("seek", { trackId: "aaaaaaaaaaa", position: 154 });
    expect(result.error).toBeUndefined();
    expect(seeks).toEqual([154]);
    expect(state.rawTime).toBe(32);
    expect(element.paused).toBe(true);
    expect(element.volume).toBe(0.6);
    expect(element.muted).toBe(false);
  });
  it("does not let a transient 3:58 player duration replace the 2:38 content length", () => {
    const { state, call } = fixture();
    state.duration = 238;
    const mixed = call();
    expect(mixed.duration).toBe(158);
    expect(mixed.time).toBeNull();
    expect(mixed.canSeek).toBe(false);
    state.duration = 158;
    state.time = 155;
    expect(call()).toMatchObject({ duration: 158, time: 155, canSeek: true });
  });
  it("does not carry the finished song's timeline into the next song", () => {
    const { state, call } = fixture();
    for (const time of [153, 154, 155]) {
      state.time = time;
      expect(call()).toMatchObject({ duration: 158, time });
    }
    state.id = state.responseId = "bbbbbbbbbbb";
    state.declared = 238;
    // The response changed first; both the player clock and raw media still describe A.
    expect(call()).toMatchObject({ duration: 238, time: null, canSeek: false });
    state.duration = 0;
    expect(call()).toMatchObject({ duration: 238, time: null, canSeek: false });
    state.duration = 238;
    state.time = 0.2;
    state.rawDuration = 158;
    state.rawTime = 157;
    expect(call()).toMatchObject({
      videoId: "bbbbbbbbbbb",
      track: "bbbbbbbbbbb",
      duration: 238,
      time: 0.2,
      canSeek: true,
    });
    state.time = 2;
    expect(call()).toMatchObject({ duration: 238, time: 2 });
    expect(
      call("seek", { trackId: "aaaaaaaaaaa", position: 154 }).error,
    ).toContain("Parça değişti");
  });
  it("suppresses timelines when loaded identity and response identity disagree", () => {
    const { state, call } = fixture();
    state.responseId = "bbbbbbbbbbb";
    expect(call()).toMatchObject({
      duration: null,
      time: null,
      canSeek: false,
    });
  });
  it("rejects positions inside the raw stream but beyond the actual song", () => {
    const { call, seeks, state } = fixture();
    expect(
      call("seek", { trackId: "aaaaaaaaaaa", position: 218 }).error,
    ).toContain("desteklenmiyor");
    expect(seeks).toEqual([]);
    expect(state.rawTime).toBe(32);
  });
  it("keeps the scoped media fallback when the player timeline API is absent", () => {
    const { state, player, call, seeks } = fixture();
    delete player.getDuration;
    delete player.getCurrentTime;
    state.rawDuration = 158;
    state.rawTime = 153;
    expect(call()).toMatchObject({
      duration: 158,
      time: 153,
      timelineSource: "media",
      canSeek: true,
    });
    expect(
      call("seek", { trackId: "aaaaaaaaaaa", position: 154 }).error,
    ).toBeUndefined();
    expect(state.rawTime).toBe(154);
    expect(seeks).toEqual([]);
  });
  it("rejects invalid/live or out-of-range clocks without borrowing raw stream time", () => {
    const { state, call } = fixture();
    for (const value of [0, NaN, Infinity, -1]) {
      state.duration = value;
      expect(call()).toMatchObject({
        duration: 158,
        time: null,
        canSeek: false,
      });
    }
    state.duration = 158;
    state.time = 250;
    expect(call()).toMatchObject({ duration: 158, time: null, canSeek: false });
    state.declared = 0;
    state.duration = Infinity;
    expect(call()).toMatchObject({
      duration: null,
      time: null,
      canSeek: false,
    });
  });
  it("still observes progress when a loading player temporarily has no video metadata", () => {
    const { player, call } = fixture();
    player.getVideoData = () => undefined;
    player.getPlayerResponse = () => null;
    expect(call()).toMatchObject({
      videoId: null,
      duration: 158,
      time: 153,
      canSeek: false,
    });
  });
  it("carries the actual YTM total separately from the exact seek duration", () => {
    const { state, call } = fixture();
    state.duration = 240.15;
    state.declared = 240;
    state.time = state.barTime = 153;
    state.barDuration = 240;
    expect(call()).toMatchObject({
      duration: 240.15,
      displayDuration: 240,
      time: 153,
    });
    state.id = state.responseId = "bbbbbbbbbbb";
    state.duration = 158.25;
    state.declared = 158;
    state.time = 0;
    // The visible bar still belongs to the old 4-minute song: never inherit it.
    expect(call()).toMatchObject({
      duration: 158.25,
      displayDuration: null,
      time: 0,
    });
    state.barDuration = 159;
    state.barTime = 0;
    expect(call()).toMatchObject({
      duration: 158.25,
      displayDuration: 159,
      time: 0,
    });
  });
});

describe("YouTube Music queue, likes and player bars", () => {
  const url = "https://music.youtube.com/watch?v=bbbbbbbbbbb";
  it("adds music after the queue without touching playback", async () => {
    const { finish, page, state } = fixture({ queue: ["aaaaaaaaaaa", "next"] });
    expect((await finish("queue", { url })).ok).toBe(true);
    expect(page.requests[0].url).toMatch(/^\/youtubei\/v1\/music\/get_queue/);
    expect(page.requests[0].body.videoIds).toEqual(["bbbbbbbbbbb"]);
    expect(page.items.at(-1)).toEqual({ id: "added" });
    expect(page.dispatched).toMatchObject({ type: "ADD_ITEMS", index: 2 });
    expect(state.paused).toBe(true);
    await finish("queue", {
      url: "https://music.youtube.com/playlist?list=PLfixture",
    });
    expect(page.requests[1].body.playlistId).toBe("PLfixture");
  });
  it("reports a queue the page did not change, and refuses other targets", async () => {
    const ignored = fixture();
    ignored.page.queued = false;
    expect((await ignored.finish("queue", { url })).error).toBeTruthy();
    const empty = fixture({ queue: [] });
    expect(empty.call().canQueue).toBe(false);
    expect((await empty.finish("queue", { url })).error).toBeTruthy();
    const other = "https://example.com/watch?v=bbbbbbbbbbb";
    expect(ignored.call("queue", { url: other }).error).toBeTruthy();
    expect(ignored.page.requests).toHaveLength(1);
  });
  it.each([false, true])(
    "likes only the current track and confirms it (new player bar: %s)",
    async (wiz) => {
      const { call, finish, page } = fixture({ wiz });
      expect(call().liked).toBe(false);
      const like = { trackId: "aaaaaaaaaaa", liked: true };
      expect((await finish("like", like)).ok).toBe(true);
      expect(call().liked).toBe(true);
      // Repeating the request must not toggle it back.
      expect((await finish("like", like)).ok).toBe(true);
      expect(page.clicks).toEqual(["like"]);
      const old = { trackId: "ccccccccccc", liked: false };
      expect((await finish("like", old)).error).toBeTruthy();
      page.likes = false;
      const ignored = { trackId: "aaaaaaaaaaa", liked: false };
      expect((await finish("like", ignored)).error).toBeTruthy();
    },
  );
  it.each([false, true])(
    "sets repeat and shuffle to the requested state (new player bar: %s)",
    async (wiz) => {
      const { call, finish, page } = fixture({ wiz });
      expect(call()).toMatchObject({ repeat: "off", shuffle: false });
      expect((await finish("repeat", { repeat: "one" })).repeat).toBeUndefined();
      expect(call().repeat).toBe("one");
      expect(page.clicks).toEqual(["repeat", "repeat"]);
      // Repeating the request must not move on to the next mode.
      expect((await finish("repeat", { repeat: "one" })).ok).toBe(true);
      expect(page.clicks).toHaveLength(2);
      expect((await finish("shuffle", { shuffle: true })).ok).toBe(true);
      expect(call().shuffle).toBe(true);
      expect((await finish("repeat", { repeat: "sometimes" })).error).toBeTruthy();
      expect(page.clicks).toHaveLength(3);
      page.stuck = true;
      expect((await finish("shuffle", { shuffle: false })).error).toBeTruthy();
      expect(page.clicks).toHaveLength(4);
    },
  );
  it("offers neither repeat nor shuffle without a queue", async () => {
    const { call, finish, page } = fixture({ queue: [] });
    expect(call()).toMatchObject({ repeat: null, shuffle: null });
    expect((await finish("shuffle", { shuffle: true })).error).toBeTruthy();
    expect(page.clicks).toEqual([]);
  });
  it("never opens the sign-in page for a like", async () => {
    const { call, finish, page } = fixture({ signedIn: false });
    expect(call().liked).toBeNull();
    const like = { trackId: "aaaaaaaaaaa", liked: true };
    expect((await finish("like", like)).error).toBeTruthy();
    expect(page.clicks).toEqual([]);
  });
  it.each([false, true])("skips with either player bar (new: %s)", (wiz) => {
    const { call, page } = fixture({ wiz });
    expect(call().canNext).toBe(true);
    expect(call("next").error).toBeUndefined();
    expect(page.clicks).toEqual(["next"]);
  });
});

describe("saving to a YouTube Music playlist", () => {
  const trackId = "aaaaaaaaaaa";
  const option = (id, title, extra) => ({
    playlistAddToOptionRenderer: {
      playlistId: id,
      title: { runs: [{ text: title }] },
      ...extra,
    },
  });
  it("lists the user's playlists through the page's own client", async () => {
    const { call, finish, page } = fixture();
    expect(call().canSave).toBe(true);
    page.answer = {
      contents: [
        {
          addToPlaylistRenderer: {
            playlists: [
              option("PLstudy", "Ders Çalış"),
              option("PLdone", "Done", { containsSelectedVideos: "ALL" }),
              option("LM", "Liked music"),
              option("bad id", "Broken"),
            ],
          },
        },
      ],
    };
    const { playlists } = await finish("playlists", { trackId });
    expect(playlists).toEqual([
      { id: "PLstudy", title: "Ders Çalış", saved: false },
      { id: "PLdone", title: "Done", saved: true },
    ]);
    expect(page.requests).toEqual([
      {
        url: "/playlist/get_add_to_playlist",
        body: { excludeWatchLater: true, videoIds: [trackId] },
      },
    ]);
  });
  it("tells an empty library from an answer it cannot read", async () => {
    const { finish, page } = fixture();
    page.answer = { contents: [{ addToPlaylistRenderer: {} }] };
    expect((await finish("playlists", { trackId })).playlists).toEqual([]);
    const other = fixture();
    other.page.answer = { contents: [{ somethingNew: {} }] };
    expect((await other.finish("playlists", { trackId })).error).toBeTruthy();
  });
  it("saves the chosen song and reports what the server refused", async () => {
    const save = async (answer, extra) => {
      const { finish, page } = fixture();
      page.answer = answer;
      const result = await finish("save", {
        trackId: "ccccccccccc",
        playlist: "PLstudy",
        ...extra,
      });
      return { result, requests: page.requests };
    };
    const saved = await save({ status: "STATUS_SUCCEEDED" });
    expect(saved.result.ok).toBe(true);
    expect(saved.requests).toEqual([
      {
        url: "/browse/edit_playlist",
        body: {
          playlistId: "PLstudy",
          actions: [
            { action: "ACTION_ADD_VIDEO", addedVideoId: "ccccccccccc" },
          ],
        },
      },
    ]);
    const twice = await save({
      status: "STATUS_FAILED",
      actions: [{ openPopupAction: { popup: { confirmDialogRenderer: {} } } }],
    });
    expect(twice.result.error).toBe("Bu şarkı zaten bu listede.");
    expect((await save({ status: "STATUS_FAILED" })).result.error).toBeTruthy();
    expect((await save(new Error("401"))).result.error).toBeTruthy();
    const invalid = await save({}, { playlist: "../x" });
    expect(invalid.result.error).toBeTruthy();
    expect(invalid.requests).toEqual([]);
  });
  it("is not offered while signed out", async () => {
    const { call, finish, page } = fixture({ signedIn: false });
    expect(call().canSave).toBe(false);
    expect((await finish("playlists", { trackId })).error).toBeTruthy();
    expect(page.requests).toEqual([]);
  });
});

describe("what comes next and the lyrics", () => {
  const runs = (...texts) => ({ runs: texts.map((text) => ({ text })) });
  const song = (videoId, title, artist, extra) => ({
    playlistPanelVideoRenderer: { videoId, title: runs(title), shortBylineText: runs(artist), ...extra },
  });
  const watch = (id) => `https://music.youtube.com/watch?v=${id}`;
  const track = (id, title, artist) => ({ kind: "track", title, artist, url: watch(id) });

  it("lists the songs after the current one, then the automatic suggestions", async () => {
    const { finish, page } = fixture();
    page.items = [
      song("played00000", "Played", "Band"),
      song("current0000", "Current", "Band", { selected: true }),
      song("next0000000", "Next", "Band", {
        thumbnail: { thumbnails: [
          { url: "https://lh3.googleusercontent.com/large", width: 544 },
          { url: "https://lh3.googleusercontent.com/small", width: 60 },
        ] },
      }),
      // A song that also has a video.
      { playlistPanelVideoWrapperRenderer: {
        primaryRenderer: song("wrapped0000", "Wrapped", "Duo"),
        counterpart: [{ counterpartRenderer: song("video000000", "Its video", "Duo") }],
      } },
      { automixPreviewVideoRenderer: {} },
      song("bad id", "Broken", "Band"),
    ];
    page.queue = { selectedItemIndex: 1, autoplay: true, automixItems: [song("auto0000000", "Suggested", "Other")] };
    expect((await finish("upcoming")).upcoming).toEqual([
      { ...track("next0000000", "Next", "Band"), cover: "https://lh3.googleusercontent.com/small" },
      track("wrapped0000", "Wrapped", "Duo"),
      track("auto0000000", "Suggested", "Other"),
    ]);
    page.queue.autoplay = false;
    expect((await finish("upcoming")).upcoming).toHaveLength(2);
    // Reading never changes the queue or playback.
    expect([page.dispatched, page.clicks, page.requests]).toEqual([undefined, [], []]);
  });
  it("finds the current song without an index, and bounds the list", async () => {
    const { finish, page } = fixture();
    page.items = [
      song("played00000", "Played", "Band"),
      song("current0000", "Current", "Band", { selected: true }),
      ...Array.from({ length: 80 }, () => song("next0000000", "Next", "Band")),
    ];
    expect((await finish("upcoming")).upcoming).toHaveLength(50);
    page.items = page.items.slice(0, 2);
    expect((await finish("upcoming")).upcoming).toEqual([]);
    expect((await fixture({ queue: [] }).finish("upcoming")).error).toBeTruthy();
  });

  const tab = (extra) => ({ tabs: [
    { tabRenderer: { title: "Up next" } },
    { tabRenderer: { endpoint: { browseEndpoint: { browseId: "MPLYt_words" } }, ...extra } },
  ] });
  const words = { contents: { sectionListRenderer: { contents: [
    { musicDescriptionShelfRenderer: { description: runs("First line\n", "Second line"), footer: runs("Source: Example") } },
  ] } } };

  it("reads the lyrics of the song on screen, also while signed out", async () => {
    for (const signedIn of [true, false]) {
      const { finish, page } = fixture({ signedIn });
      page.answer = (body) => (body.videoId ? tab() : words);
      expect((await finish("lyrics", { trackId: "ccccccccccc" })).lyrics).toEqual({
        text: "First line\nSecond line", source: "Source: Example",
      });
      expect(page.requests).toEqual([
        { url: "/next", body: { videoId: "ccccccccccc" } },
        { url: "/browse", body: { browseId: "MPLYt_words" } },
      ]);
    }
  });
  it("tells a song without lyrics from an answer it cannot read", async () => {
    const read = async (answer, extra) => {
      const { finish, page } = fixture();
      page.answer = answer;
      return finish("lyrics", { trackId: "ccccccccccc", ...extra });
    };
    const none = { text: "", source: "" };
    expect((await read(() => tab({ unselectable: true }))).lyrics).toEqual(none);
    expect((await read((body) => (body.videoId ? tab() : { contents: { messageRenderer: {} } }))).lyrics).toEqual(none);
    for (const answer of [{ somethingNew: {} }, new Error("offline"), (body) => (body.videoId ? tab() : { somethingNew: {} })])
      expect((await read(answer)).error).toContain("sözleri okunamadı");
    expect((await read(() => tab(), { trackId: "../x" })).error).toBeTruthy();
  });
});

describe("reading the YouTube Music library", () => {
  const runs = (...texts) => ({ runs: texts.map((text) => ({ text })) });
  const row = (browseId, title, subtitle, extra) => ({
    musicTwoRowItemRenderer: {
      title: runs(title),
      subtitle: runs(...subtitle.split(/( • )/)),
      navigationEndpoint: { browseEndpoint: { browseId } },
      ...extra,
    },
  });
  const grid = (items, continuations) => ({
    contents: { singleColumnBrowseResultsRenderer: { gridRenderer: { items, continuations } } },
  });
  const album = {
    menu: { items: [{ watchPlaylistEndpoint: { playlistId: "OLAK5uy_harbor" } }, { watchPlaylistEndpoint: { playlistId: "RDAMPLOLAK5uy_harbor" } }] },
    thumbnailRenderer: { musicThumbnailRenderer: { thumbnail: { thumbnails: [
      { url: "https://yt3.googleusercontent.com/large", width: 544 },
      { url: "https://yt3.googleusercontent.com/small", width: 226 },
    ] } } },
  };
  const pages = {
    FEmusic_library_landing: grid([
      row("VLLM", "Liked music", "Auto playlist"),
      row("VLPLstudy", "Gece Çalışması", "Playlist • Alex • 24 tracks"),
      row("MPREb_harbor", "Quiet Harbor", "Album • Example Trio • 2019", album),
      row("UCartist", "Example Singer", "Artist • 12K subscribers"),
      row("VLSE", "Episodes for later", "Auto playlist"),
    ]),
    FEmusic_liked_playlists: grid(
      [
        { musicTwoRowItemRenderer: { title: runs("New playlist"), navigationEndpoint: { createPlaylistEndpoint: {} } } },
        row("VLPLstudy", "Gece Çalışması", "Alex • 24 tracks"),
      ],
      [{ nextContinuationData: { continuation: "more" } }],
    ),
    FEmusic_liked_albums: grid([row("MPREb_harbor", "Quiet Harbor", "Album • Example Trio • 2019", album)]),
    more: { continuationContents: { gridContinuation: { items: [row("VLPLroad", "Road Trip", "Alex • 58 tracks")] } } },
  };
  const answer = (body) => pages[body.browseId || body.continuation];

  it("lists playlists and albums by recent activity, then the older ones", async () => {
    const { finish, page } = fixture();
    page.answer = answer;
    const { collection } = await finish("collection");
    const list = (id) => `https://music.youtube.com/playlist?list=${id}`;
    expect(collection).toEqual([
      { kind: "playlist", title: "Liked music", artist: "", detail: "Auto playlist", url: list("LM") },
      { kind: "playlist", title: "Gece Çalışması", artist: "Alex", detail: "24 tracks", url: list("PLstudy") },
      {
        kind: "album", title: "Quiet Harbor", artist: "Example Trio", detail: "2019",
        url: list("OLAK5uy_harbor"), cover: "https://yt3.googleusercontent.com/small",
      },
      { kind: "playlist", title: "Road Trip", artist: "Alex", detail: "58 tracks", url: list("PLroad") },
    ]);
    expect(page.requests.every((request) => request.url === "/browse")).toBe(true);
  });
  it("tells an empty library from an answer it cannot read", async () => {
    const empty = fixture();
    empty.page.answer = grid([]);
    expect((await empty.finish("collection")).collection).toEqual([]);
    const other = fixture();
    other.page.answer = { contents: { somethingNew: {} } };
    expect((await other.finish("collection")).error).toContain("kitaplığı okunamadı");
  });
  it("asks nothing while signed out", async () => {
    const { finish, page } = fixture({ signedIn: false });
    expect((await finish("collection")).error).toContain("oturum");
    expect(page.requests).toEqual([]);
  });
});

describe("changing what comes next", () => {
  const item = (index, id = `song${index}`.padEnd(11, "0")) => ({
    playlistPanelVideoRenderer: {
      videoId: id,
      title: { runs: [{ text: `Song ${index}` }] },
      shortBylineText: { runs: [{ text: "Band" }] },
      navigationEndpoint: { watchEndpoint: { videoId: id, index } },
    },
  });
  // Two played or playing songs, two queued ones and three suggestions.
  function queue() {
    const result = fixture();
    result.page.items = [item(0), item(1), item(2), item(3)];
    result.page.queue = { selectedItemIndex: 1, autoplay: true, isRaarEnabled: true, automixItems: [item(4), item(5), item(6)] };
    const order = async () =>
      (await result.finish("upcoming", { entries: true })).upcoming.map((song) => song.entry).join("");
    return { ...result, order };
  }

  it("names each place only for a desktop version that asks", async () => {
    const { finish, order } = queue();
    expect(await order()).toBe("23456");
    expect((await finish("upcoming")).upcoming[0]).not.toHaveProperty("entry");
  });

  it.each([
    ["a queued song down", "2", "3", "32456", 0],
    ["a queued song to the front", "3", undefined, "32456", 0],
    ["a suggestion right after the current song", "6", undefined, "62345", 1],
    ["a suggestion between queued songs", "5", "2", "25346", 1],
    ["a queued song among the suggestions", "2", "5", "34526", 2],
    ["a suggestion down among the suggestions", "4", "6", "23564", 3],
    ["a suggestion up among the suggestions", "6", "4", "23465", 2],
    ["a song after one that has just started", "3", "1", "32456", 0],
    ["a song after one that has finished", "3", "0", "32456", 0],
  ])("moves %s", async (_, entry, after, expected, promoted) => {
    const { finish, order, page, state } = queue();
    expect(await finish("queueMove", { entry, after })).toMatchObject({ ok: true });
    expect(await order()).toBe(expected);
    expect(page.items).toHaveLength(4 + promoted);
    // The page would otherwise be free to replace what the user arranged.
    expect(page.queue.isRaarEnabled).toBe(false);
    expect([page.queue.selectedItemIndex, state.paused, page.clicks]).toEqual([1, true, []]);
  });

  it("tells two places of the same song apart", async () => {
    const { finish, order, page } = queue();
    page.items = [item(0), item(1), item(2, "same0000000"), item(3, "same0000000")];
    await finish("queueRemove", { entry: "3" });
    expect(await order()).toBe("2456");
    await finish("queueRemove", { entry: "5" });
    expect(await order()).toBe("246");
  });

  it("refuses songs that are no longer ahead, and changes nothing", async () => {
    for (const [action, extra] of [
      ["queueMove", { entry: "1" }],
      ["queueMove", { entry: "9" }],
      ["queueMove", { entry: "6", after: "9" }],
      ["queueMove", { entry: "2", after: "2" }],
      ["queueMove", {}],
      ["queueRemove", { entry: "0" }],
      ["queuePlay", { entry: "1" }],
    ]) {
      const { finish, order, page } = queue();
      expect((await finish(action, extra)).error).toBeTruthy();
      expect(await order()).toBe("23456");
      expect(page.changes).toEqual([]);
    }
    const ignored = queue();
    ignored.page.queued = false;
    expect((await ignored.finish("queueMove", { entry: "3" })).error).toContain("sayfayı yenileyin");
  });

  it("jumps to a song or a suggestion, starts it and keeps the others", async () => {
    const queued = queue();
    expect((await queued.finish("queuePlay", { entry: "3" })).ok).toBe(true);
    expect([queued.state.id, queued.state.paused]).toEqual(["song3000000", false]);
    expect(await queued.order()).toBe("456");
    const suggested = queue();
    expect((await suggested.finish("queuePlay", { entry: "5" })).ok).toBe(true);
    expect(suggested.state.id).toBe("song5000000");
    expect(await suggested.order()).toBe("46");
  });

  it("does not jump during an ad", async () => {
    const { finish, order, state } = queue();
    state.ad = true;
    expect((await finish("queuePlay", { entry: "3" })).error).toContain("Reklam");
    expect(await order()).toBe("23456");
  });
});

describe("suggestions from the home page", () => {
  const runs = (...texts) => ({ runs: texts.map((text) => ({ text })) });
  const column = (...texts) => ({ musicResponsiveListItemFlexColumnRenderer: { text: runs(...texts) } });
  const row = (videoId, title, artist, extra) => ({
    musicResponsiveListItemRenderer: {
      playlistItemData: { videoId }, flexColumns: [column(title), column(...artist)], ...extra,
    },
  });
  const shelf = (...contents) => ({ musicCarouselShelfRenderer: { contents } });
  const list = { musicTwoRowItemRenderer: { title: runs("Party"), navigationEndpoint: { browseEndpoint: { browseId: "VLRDparty" } } } };
  const next = (continuation) => [{ nextContinuationData: { continuation } }];
  const home = (contents, continuations) => ({
    contents: { singleColumnBrowseResultsRenderer: { tabs: [{ tabRenderer: { content: { sectionListRenderer: { contents, continuations } } } }] } },
  });
  const more = (contents, continuations) => ({ continuationContents: { sectionListContinuation: { contents, continuations } } });
  const watch = (id) => `https://music.youtube.com/watch?v=${id}`;

  const card = (videoId, title, subtitle, type) => ({
    musicTwoRowItemRenderer: {
      title: runs(title), subtitle: runs(...subtitle),
      thumbnailRenderer: { musicThumbnailRenderer: { thumbnail: { thumbnails: [{ url: `https://i.ytimg.com/${videoId}`, width: 226 }] } } },
      navigationEndpoint: { watchEndpoint: { videoId, watchEndpointMusicSupportedConfigs: { watchEndpointMusicConfig: { musicVideoType: `MUSIC_VIDEO_TYPE_${type}` } } } },
    },
  });
  const shown = (browseId, response) => ({ mainContent: { endpoint: { data: { browseId } }, response } });
  const titles = (answer) => answer.suggestions.map((song) => song.title);

  it("follows the home page on screen from the top, with its cards and rows", async () => {
    const { call, finish, page } = fixture();
    const pages = {
      two: more([
        shelf(
          row("ccccccccccc", "Row", ["Band", " & ", "Guest", " • ", "12M plays"], {
            thumbnail: { musicThumbnailRenderer: { thumbnail: { thumbnails: [
              { url: "https://lh3.googleusercontent.com/large", width: 544 },
              { url: "https://lh3.googleusercontent.com/small", width: 60 },
            ] } } },
          }),
          row(undefined, "Second row", ["Duo"], { overlay: { watchEndpoint: { videoId: "ddddddddddd" } } }),
          row("bad id", "Broken", ["Band"]),
          row("eeeeeeeeeee", "", ["Band"]),
        ),
      ]),
    };
    page.answer = (body) => pages[body.browseId || body.continuation];
    page.navigation = shown("FEmusic_home", home([
      shelf(
        card("aaaaaaaaaaa", "Song card", ["Şarkı", " • ", "Singer"], "ATV"),
        list,
        card("bbbbbbbbbbb", "Video card", ["Uploader", " • ", "9,3 Mn görüntüleme"], "UGC"),
      ),
      shelf(card("aaaaaaaaaaa", "Song card", ["Şarkı", " • ", "Singer"], "ATV")),
    ], next("two")));
    expect((await finish("suggestions")).suggestions).toEqual([
      { kind: "track", title: "Song card", artist: "Singer", url: watch("aaaaaaaaaaa"), cover: "https://i.ytimg.com/aaaaaaaaaaa" },
      { kind: "track", title: "Video card", artist: "Uploader", url: watch("bbbbbbbbbbb"), cover: "https://i.ytimg.com/bbbbbbbbbbb" },
      { kind: "track", title: "Row", artist: "Band & Guest", url: watch("ccccccccccc"), cover: "https://lh3.googleusercontent.com/small" },
      { kind: "track", title: "Second row", artist: "Duo", url: watch("ddddddddddd") },
    ]);
    // Another copy of the page would be arranged differently.
    expect(page.requests.map(({ body }) => body)).toEqual([{ continuation: "two" }]);
    // Reading never changes the queue or playback, and the same page is read once.
    expect((await finish("suggestions")).suggestions).toHaveLength(4);
    expect([page.requests.length, page.dispatched, page.clicks]).toEqual([1, undefined, []]);

    // Reloaded, then covered by an artist's page: the last home page counts.
    const many = Array.from({ length: 12 }, (_, i) => card(`new${String(i).padStart(8, "0")}`, `New ${i}`, ["Band"], "UGC"));
    page.navigation = shown("FEmusic_home", home([shelf(...many)], next("two")));
    call();
    page.navigation = shown("UCartist", home([shelf(card("fffffffffff", "Artist's own", ["Band"], "ATV"))]));
    expect(titles(await finish("suggestions"))).toEqual(many.map((_, i) => `New ${i}`));
    expect(page.requests).toHaveLength(1);
  });
  it("goes on to the next songs of the page, then starts again", async () => {
    const { finish, page } = fixture();
    const songs = (from, count) => shelf(...Array.from({ length: count }, (_, i) => card(`id${String(from + i).padStart(9, "0")}`, `${from + i}`, ["Band"], "UGC")));
    const numbers = (from, count) => Array.from({ length: count }, (_, i) => String(from + i));
    page.answer = () => more([songs(25, 10)]);
    page.navigation = shown("FEmusic_home", home([songs(0, 25)], next("two")));
    const ask = async (extra) => titles(await finish("suggestions", extra));
    expect(await ask({})).toEqual(numbers(0, 20));
    expect(await ask({ more: true })).toEqual(numbers(20, 15));
    // Reading again without the button keeps the place.
    expect(await ask({})).toEqual(numbers(20, 15));
    expect(await ask({ more: true })).toEqual(numbers(0, 20));
    expect(page.requests.map(({ body }) => body)).toEqual([{ continuation: "two" }]);
    await ask({ more: true });
    // The user reloaded the page: its first songs are new.
    page.navigation = shown("FEmusic_home", home([songs(50, 25)]));
    expect(await ask({ more: true })).toEqual(numbers(50, 20));

    // Short parts leave no song out.
    page.answer = ({ continuation }) => (continuation === "a" ? more([songs(120, 10)], next("b")) : more([songs(130, 5)]));
    page.navigation = shown("FEmusic_home", home([songs(100, 20)], next("a")));
    for (const [from, count] of [[100, 20], [120, 10], [130, 5], [100, 20]]) expect(await ask({ more: true })).toEqual(numbers(from, count));
  });
  it("asks for the home page when it was never shown, and keeps that answer", async () => {
    const { finish, page } = fixture();
    page.navigation = shown("UCartist", home([shelf(card("fffffffffff", "Artist's own", ["Band"], "ATV"))]));
    page.answer = () => home([shelf(card("aaaaaaaaaaa", "Song card", ["Song", " • ", "Singer"], "ATV"))]);
    for (let i = 0; i < 2; i++) expect(titles(await finish("suggestions"))).toEqual(["Song card"]);
    expect(page.requests.map(({ body }) => body)).toEqual([{ browseId: "FEmusic_home" }]);
  });
  it("works while signed out, and gives up after a few pages without songs", async () => {
    const { finish, page } = fixture({ signedIn: false });
    page.answer = (body) => (body.browseId ? home([shelf(list)], next("again")) : more([shelf(list)], next("again")));
    expect((await finish("suggestions")).suggestions).toEqual([]);
    expect(page.requests).toHaveLength(5);
  });
  it("bounds the list and reports a page it cannot read", async () => {
    const { finish, page } = fixture();
    page.answer = () => home([shelf(...Array.from({ length: 40 }, (_, i) => row(`song${String(i).padStart(7, "0")}`, "Song", ["Band"])))]);
    expect((await finish("suggestions")).suggestions).toHaveLength(20);
    const other = fixture();
    other.page.answer = () => { throw new Error("offline"); };
    expect((await other.finish("suggestions")).error).toContain("önerileri okunamadı");
  });
});
