import { test, expect, chromium } from "@playwright/test";
import { createHmac } from "node:crypto";
import { createServer } from "node:http";
import { mkdtemp, rm, cp, readFile, writeFile } from "node:fs/promises";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { resolve, join } from "node:path";

test("paired extension reports sanitized URLs to the loopback bridge", async () => {
  test.setTimeout(150000);
  const bodies: {
    url: string | null;
    authorization: string;
    host: string;
    acknowledged?: string;
    musicPlaying?: boolean;
    commandError?: string;
    musicTransition?: boolean;
    musicVolume?: number;
    music?: { track: string; artist: string; duration: number; displayDuration?: number; position: number; canSeek: boolean; canNext: boolean; artwork: string; canSave?: boolean; shuffle?: boolean; repeat?: string; canRepeatOne?: boolean };
    commandResult?: { playlists?: { id: string; title: string; saved: boolean }[]; collection?: { title: string }[]; suggestions?: { title: string }[] };
  }[] = [];
  let command: {
    id: string;
    action: string;
    volume: number | null;
    url?: string;
    fadeMs?: number;
    pause?: boolean;
    position?: number;
    trackId?: string;
    playlist?: string; shuffle?: boolean; repeat?: string;
  } | null = null;
  let pushOnly = false;
  let commandRequests = 0;
  let helloAuthorization = false;
  const server = createServer((request, response) => {
    if (request.url === "/hello") {
      // The extension must not reveal the key before this answer.
      helloAuthorization ||= !!request.headers.authorization;
      response.end(
        createHmac("sha256", "a".repeat(64))
          .update(`deskody-bridge:${request.headers["x-deskody-nonce"]}`)
          .digest("hex"),
      );
      return;
    }
    if (request.url === "/commands") {
      commandRequests++;
      const after = request.headers["x-deskody-after"];
      const deadline = Date.now() + 20000;
      const timer = setInterval(() => {
        if ((command && command.id !== after) || Date.now() >= deadline) {
          clearInterval(timer);
          response.writeHead(200, { "Content-Type": "application/json" });
          response.end(JSON.stringify(command?.id !== after ? command : null));
        }
      }, 10);
      response.on("close", () => clearInterval(timer));
      return;
    }
    let body = "";
    request.on("data", (chunk) => {
      body += chunk;
    });
    request.on("end", () => {
      try {
        bodies.push({
          ...JSON.parse(body),
          authorization: request.headers.authorization,
          host: request.headers.host,
        });
      } catch {
        /* ignore non-JSON probes */
      }
      response.writeHead(200, { "Content-Type": "application/json", "x-deskody-media-version": "1", "x-deskody-command-version": "1" });
      response.end(JSON.stringify(pushOnly ? null : command));
    });
  });
  await new Promise<void>((ok, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", ok);
  });
  const port = (server.address() as AddressInfo).port;
  const profile = await mkdtemp(join(tmpdir(), "music-optimizer-extension-"));
  // Isolate the fixture endpoint so a running desktop app keeps its real bridge.
  const extension = join(profile, "extension");
  await cp(resolve("browser-extension"), extension, { recursive: true });
  for (const file of ["background.js", "manifest.json"]) {
    const path = join(extension, file);
    await writeFile(
      path,
      (await readFile(path, "utf8")).replaceAll(
        "127.0.0.1:43827",
        `127.0.0.1:${port}`,
      ),
    );
  }
  // Has the rights of the extension's own script inside YouTube Music.
  const manifestPath = join(extension, "manifest.json");
  const manifest = JSON.parse(await readFile(manifestPath, "utf8"));
  manifest.content_scripts.push({ matches: ["http://127.0.0.1/*"], js: ["probe.js"] });
  await writeFile(manifestPath, JSON.stringify(manifest));
  await writeFile(
    join(extension, "probe.js"),
    `chrome.storage.local.get("token").then(
        ({ token }) => { document.documentElement.dataset.key = token ? "readable" : "empty"; },
        () => { document.documentElement.dataset.key = "denied"; });\n`,
  );
  const context = await chromium.launchPersistentContext(
    join(profile, "user-data"),
    {
      channel: "chromium",
      headless: true,
      // Playwright mutes headless Chromium by default, hiding audible-output regressions.
      ignoreDefaultArgs: ["--mute-audio"],
      args: [
        `--disable-extensions-except=${extension}`,
        `--load-extension=${extension}`,
      ],
    },
  );
  try {
    let [worker] = context.serviceWorkers();
    if (!worker) worker = await context.waitForEvent("serviceworker");
    const id = new URL(worker.url()).hostname;
    const page = await context.newPage();
    await page.goto(`chrome-extension://${id}/options.html`);
    await expect(page).toHaveTitle("Deskody · Pairing");
    await expect(page.getByRole("listitem")).toHaveCount(3);
    await page.getByLabel("Pairing key").fill("a".repeat(64));
    await page.getByRole("button", { name: "Agree and connect" }).click();
    await expect(page.getByRole("status")).toHaveText("Connected", { timeout: 15000 });
    await page.goto("http://127.0.0.1:1420/?private=secret#sensitive");
    await expect
      .poll(() => bodies.some((b) => b.url === "http://127.0.0.1:1420/"), {
        timeout: 15000,
      })
      .toBe(true);
    expect(bodies.every((b) => !b.url?.includes("secret"))).toBe(true);
    expect(
      bodies.every(
        (b) =>
          b.authorization === `Bearer ${"a".repeat(64)}` &&
          b.host === `127.0.0.1:${port}`,
      ),
    ).toBe(true);
    expect(helloAuthorization).toBe(false);
    await expect(page.locator("html")).toHaveAttribute("data-key", "denied");
    // Exercise actual media APIs on a local, intercepted page matching the YTM content script.
    const wav = Buffer.alloc(44 + 8000 * 2);
    wav.write("RIFF", 0);
    wav.writeUInt32LE(wav.length - 8, 4);
    wav.write("WAVEfmt ", 8);
    wav.writeUInt32LE(16, 16);
    wav.writeUInt16LE(1, 20);
    wav.writeUInt16LE(1, 22);
    wav.writeUInt32LE(8000, 24);
    wav.writeUInt32LE(16000, 28);
    wav.writeUInt16LE(2, 32);
    wav.writeUInt16LE(16, 34);
    wav.write("data", 36);
    wav.writeUInt32LE(wav.length - 44, 40);
    // Non-silent audio is essential: a zero-filled WAV cannot catch a muted output path.
    for (let sample = 0; sample < 8000; sample++)
      wav.writeInt16LE(
        Math.round(Math.sin((2 * Math.PI * 440 * sample) / 8000) * 8000),
        44 + sample * 2,
      );
    let navigations = 0;
    const dialogs: string[] = [];
    page.on("dialog", async (dialog) => {
      dialogs.push(dialog.type());
      await dialog.dismiss();
    });
    await page.route("https://music.youtube.com/**", (route) => {
      if (route.request().isNavigationRequest()) navigations++;
      return route.fulfill({
        contentType: "text/html",
        body: `<title>Test music</title><ytmusic-app><div id="links"></div></ytmusic-app><video id="empty-preview"></video><div id="movie_player"><audio loop src="data:audio/wav;base64,${wav.toString("base64")}"></audio></div><button onclick="document.querySelector('audio').play()">Start</button><ytmusic-player-bar><button class="next-button" onclick="window.currentVideoId='bbbbbbbbbbb'; window.skips++">Next</button><button class="previous-button" onclick="window.currentVideoId='aaaaaaaaaaa'; window.skips++">Previous</button></ytmusic-player-bar>
        <script>
          window.documentIdentity = crypto.randomUUID();
          window.beforeUnloadCount = 0;
          window.routeCalls = 0;
          window.currentVideoId = 'aaaaaaaaaaa';
          window.skips = 0;
          navigator.mediaSession.metadata = new MediaMetadata({title: 'Fixture song', artist: 'Fixture artist', artwork:[{src:'https://i.ytimg.com/vi/aaaaaaaaaaa/hqdefault.jpg',sizes:'300x300'}]});
          window.metadataMode = 'response';
          window.normalizeUrl = true;
          window.replaceMedia = false;
          window.autoplayRoute = false;
          window.lastEndpoint = null;
          window.addEventListener('beforeunload', (event) => { window.beforeUnloadCount++; event.preventDefault(); event.returnValue = ''; });
          document.querySelector('#movie_player').getVideoData = () => { throw new Error('Not available in this player version'); };
          document.querySelector('#movie_player').getPlayerResponse = () => window.metadataMode === 'response' ? ({videoDetails: {videoId: window.currentVideoId}}) : null;
          document.querySelector('#movie_player').getVolume = () => document.querySelector('audio').volume * 100;
          document.querySelector('#movie_player').setVolume = (v) => { document.querySelector('audio').volume = v / 100; };
          document.querySelector('#movie_player').isMuted = () => document.querySelector('audio').muted;
          document.querySelector('#movie_player').mute = () => { document.querySelector('audio').muted = true; };
          document.querySelector('#movie_player').unMute = () => { document.querySelector('audio').muted = false; };
          document.querySelector('ytmusic-app').addEventListener('yt-navigate', (event) => {
            window.routeCalls++;
            const endpoint = event.detail.endpoint;
            window.lastEndpoint = endpoint;
            const target = new URL(endpoint.commandMetadata.webCommandMetadata.url, location.href);
            let audio = document.querySelector('audio');
            audio.pause();
            if (window.replaceMedia) {
              const replacement = audio.cloneNode(true);
              audio.replaceWith(replacement);
              audio = replacement;
            }
            const address = new URL(target);
            if (window.normalizeUrl && target.pathname === '/watch') address.searchParams.delete('list');
            history.pushState({}, '', address);
            if (window.metadataMode === 'load') audio.load();
            if (window.autoplayRoute) audio.play();
            window.currentVideoId = null;
            document.querySelector('#links').replaceChildren();
            if (target.pathname === '/playlist' && target.searchParams.get('list') !== 'PLblocked') {
              const link = document.createElement('a');
              link.href = '/watch?v=LkoXilp7FPY&list=' + target.searchParams.get('list');
              link.textContent = 'First song';
              document.querySelector('#links').append(link);
            }
            setTimeout(() => { window.currentVideoId = endpoint.watchEndpoint?.videoId || null; }, 150);
          });
        </script>`,
      });
    });
    await page.goto("https://music.youtube.com/");
    await page.getByRole("button", { name: "Start" }).click();
    await expect
      .poll(() => bodies.some((b) => b.musicPlaying === true))
      .toBe(true);
    await expect.poll(() => commandRequests).toBeGreaterThan(0);
    pushOnly = true; // Heartbeats cannot deliver this command: only the fast channel can.
    const pauseStarted = Date.now();
    command = { id: "pause-test", action: "pause", volume: null };
    await expect
      .poll(() =>
        bodies.some((b) => b.acknowledged === "pause-test" && !b.commandError),
      )
      .toBe(true);
    expect(
      await page
        .locator("audio")
        .evaluate((element: HTMLAudioElement) => element.paused),
    ).toBe(true);
    expect(Date.now() - pauseStarted).toBeLessThan(1000);
    pushOnly = false;
    expect(bodies[0].music).toBeUndefined(); // New metadata is negotiated, safe for old desktop versions.
    await expect.poll(() => bodies.some(b => b.music?.canSeek && b.music.canNext && b.music.track === "Fixture song" && b.music.artist === "Fixture artist")).toBe(true);
    expect(bodies.find(b => b.music?.canSeek)?.music?.duration).toBeCloseTo(1);
    command = { id: "seek-test", action: "seek", volume: null, position: 0.5, trackId: "aaaaaaaaaaa" };
    await expect.poll(() => bodies.some(b => b.acknowledged === "seek-test" && !b.commandError)).toBe(true);
    expect(bodies.find(b => b.acknowledged === "seek-test")?.music?.position).toBeCloseTo(0.5, 1);
    expect(await page.locator("audio").evaluate((e:HTMLAudioElement)=>e.currentTime)).toBeCloseTo(0.5, 1);
    expect(await page.locator("audio").evaluate((e:HTMLAudioElement)=>e.paused)).toBe(true);
    for (const action of ["next", "previous"]) {
      command = { id: `${action}-test`, action, volume: null };
      await expect.poll(() => bodies.filter(b => b.acknowledged === `${action}-test` && !b.commandError).length).toBeGreaterThan(1);
    }
    expect(await page.evaluate(()=>(window as any).skips)).toBe(2);
    // A signed-in page answers through its own client; the playlists come back once.
    await page.evaluate(() => {
      (window as any).ytcfg = { get: (key: string) => key === "LOGGED_IN" };
      (document.querySelector("ytmusic-app") as any).networkManager = {
        fetch: async (path: string, body: any) => body?.browseId === "FEmusic_home"
          ? { contents: { musicCarouselShelfRenderer: { contents: Array.from({ length: 21 }, (_, i) => ({ musicResponsiveListItemRenderer: { playlistItemData: { videoId: "ccccccccc" + (10 + i) },
              flexColumns: ["Suggested " + i, "Band"].map((text) => ({ musicResponsiveListItemFlexColumnRenderer: { text: { runs: [{ text }] } } })) } })) } } }
          : path === "/browse"
          ? { contents: { gridRenderer: { items: [{ musicTwoRowItemRenderer: { title: { runs: [{ text: "Study" }] },
              navigationEndpoint: { browseEndpoint: { browseId: "VLPLstudy" } } } }] } } }
          : path.endsWith("get_add_to_playlist")
          ? { contents: [{ addToPlaylistRenderer: { playlists: [{ playlistAddToOptionRenderer: { playlistId: "PLstudy", title: { simpleText: "Study" } } }] } }] }
          : { status: "STATUS_SUCCEEDED" },
      };
    });
    await expect.poll(() => bodies.at(-1)?.music?.canSave).toBe(true);
    expect(bodies.some(b => b.commandResult)).toBe(false);
    command = { id: "playlists-test", action: "playlists", volume: null, trackId: "aaaaaaaaaaa" };
    await expect.poll(() => bodies.find(b => b.acknowledged === "playlists-test")?.commandResult)
      .toEqual({ playlists: [{ id: "PLstudy", title: "Study", saved: false }] });
    command = { id: "library-test", action: "collection", volume: null };
    await expect.poll(() => bodies.find(b => b.acknowledged === "library-test")?.commandResult)
      .toEqual({ collection: [{ kind: "playlist", title: "Study", artist: "", detail: "", url: "https://music.youtube.com/playlist?list=PLstudy" }] });
    command = { id: "suggestions-test", action: "suggestions", volume: null };
    await expect.poll(() => bodies.find(b => b.acknowledged === "suggestions-test")?.commandResult?.suggestions?.length).toBe(20);
    command = { id: "more-suggestions-test", action: "suggestions", volume: null, more: true };
    await expect.poll(() => bodies.find(b => b.acknowledged === "more-suggestions-test")?.commandResult)
      .toEqual({ suggestions: [{ kind: "track", title: "Suggested 20", artist: "Band", url: "https://music.youtube.com/watch?v=ccccccccc30" }] });
    // The page's queue holds both modes; its own buttons change them.
    await page.evaluate(() => {
      const queue: any = { items: [{}], repeatMode: "NONE", shuffleEnabled: false };
      const list: any = document.createElement("ytmusic-player-queue");
      list.queue = { store: { store: { getState: () => ({ queue }), dispatch() {} } } };
      const add = (name: string, press: () => void) => {
        const holder = document.createElement("div");
        holder.className = name;
        holder.append(document.createElement("button"));
        holder.firstElementChild!.addEventListener("click", press);
        document.querySelector("ytmusic-player-bar")!.append(holder);
      };
      add("repeat", () => { queue.repeatMode = ({ NONE: "ALL", ALL: "ONE", ONE: "NONE" } as any)[queue.repeatMode]; });
      add("shuffle", () => { queue.shuffleEnabled = !queue.shuffleEnabled; });
      document.body.append(list);
    });
    await expect.poll(() => bodies.at(-1)?.music).toMatchObject({ shuffle: false, repeat: "off", canRepeatOne: true });
    command = { id: "shuffle-test", action: "shuffle", volume: null, shuffle: true };
    await expect.poll(() => bodies.find(b => b.acknowledged === "shuffle-test" && !b.commandError)?.music).toMatchObject({ shuffle: true });
    command = { id: "repeat-test", action: "repeat", volume: null, repeat: "one" };
    await expect.poll(() => bodies.find(b => b.acknowledged === "repeat-test" && !b.commandError)?.music).toMatchObject({ repeat: "one" });
    command = { id: "save-test", action: "save", volume: null, trackId: "aaaaaaaaaaa", playlist: "PLstudy" };
    await expect.poll(() => bodies.some(b => b.acknowledged === "save-test" && !b.commandError && !b.commandResult)).toBe(true);
    command = { id: "stale-seek", action: "seek", volume: null, position: 0.1, trackId: "bbbbbbbbbbb" };
    await expect.poll(() => bodies.find(b => b.acknowledged === "stale-seek")?.commandError).toContain("Parça değişti");
    expect(await page.locator("audio").evaluate((e:HTMLAudioElement)=>e.currentTime)).toBeCloseTo(0.5, 1);
    // Reproduce the reported 2:38 -> 3:58 corruption through the real extension:
    // content/player time is 158 seconds, while the raw media advertises 238.
    command = null;
    const contentStart = bodies.length;
    await page.evaluate(() => {
      const p = document.querySelector("#movie_player") as any;
      const audio = document.querySelector("audio")!;
      const state = { id: "aaaaaaaaaaa", declared: 158, duration: 158, time: 153, seeks: [] as number[] };
      (window as any).timelineFixture = { state, original: {
        getVideoData: p.getVideoData, getPlayerResponse: p.getPlayerResponse,
        getDuration: p.getDuration, getCurrentTime: p.getCurrentTime, seekTo: p.seekTo,
      } };
      Object.defineProperty(audio, "duration", { configurable: true, get: () => 238 });
      const progress = document.createElement("div") as any;
      progress.id = "progress-bar";
      progress.max = 158; progress.value = 153;
      document.querySelector("ytmusic-player-bar")!.append(progress);
      p.getVideoData = () => ({ video_id: state.id, title: state.id, author: "Timeline fixture" });
      p.getPlayerResponse = () => ({ videoDetails: { videoId: state.id, lengthSeconds: String(state.declared) } });
      p.getDuration = () => state.duration;
      p.getCurrentTime = () => state.time;
      p.seekTo = (position: number) => { state.seeks.push(position); state.time = position; };
    });
    await expect.poll(() => bodies.slice(contentStart).some(b => b.music?.duration === 158 && b.music.position === 153)).toBe(true);
    command = { id: "content-tail-seek", action: "seek", volume: null, position: 154, trackId: "aaaaaaaaaaa" };
    await expect.poll(() => bodies.find(b => b.acknowledged === "content-tail-seek")).toBeTruthy();
    const tailAck = bodies.find(b => b.acknowledged === "content-tail-seek");
    expect(tailAck?.commandError).toBeFalsy();
    expect(tailAck?.music?.duration).toBe(158);
    expect(tailAck?.music?.position).toBe(154);
    expect(tailAck?.music?.displayDuration).toBe(158);
    expect(await page.evaluate(() => (window as any).timelineFixture.state.seeks)).toEqual([154]);
    expect(await page.locator("audio").evaluate((e: HTMLAudioElement) => e.currentTime)).toBeCloseTo(.5, 1);
    const nextStart = bodies.length;
    await page.evaluate(() => Object.assign((window as any).timelineFixture.state, { id: "bbbbbbbbbbb", declared: 238 }));
    await expect.poll(() => bodies.slice(nextStart).some(b => b.music?.duration === 238 && b.music.position == null && !b.music.canSeek)).toBe(true);
    const loadedStart = bodies.length;
    await page.evaluate(() => {
      Object.assign((window as any).timelineFixture.state, { duration: 238.15, time: .2 });
      Object.assign(document.querySelector("ytmusic-player-bar #progress-bar")!, { max: 238, value: .2 });
    });
    await expect.poll(() => bodies.slice(loadedStart).some(b => b.music?.duration === 238.15 && b.music.displayDuration === 238 && b.music.position === .2 && b.music.canSeek)).toBe(true);
    await page.evaluate(() => {
      const { original } = (window as any).timelineFixture;
      Object.assign(document.querySelector("#movie_player")!, original);
      delete (document.querySelector("audio") as any).duration;
      document.querySelector("ytmusic-player-bar #progress-bar")!.remove();
      delete (window as any).timelineFixture;
    });
    command = { id: "volume-test", action: "volume", volume: 0.2 };
    await expect
      .poll(() =>
        bodies.some((b) => b.acknowledged === "volume-test" && !b.commandError),
      )
      .toBe(true);
    expect(
      await page
        .locator("audio")
        .evaluate((element: HTMLAudioElement) => element.volume),
    ).toBeCloseTo(0.2);
    command = { id: "play-test", action: "play", volume: null };
    await expect
      .poll(() =>
        bodies.some((b) => b.acknowledged === "play-test" && !b.commandError),
      )
      .toBe(true);
    expect(
      await page
        .locator("audio")
        .evaluate((element: HTMLAudioElement) => element.paused),
    ).toBe(false);

    const documentIdentity = await page.evaluate(
      () =>
        (window as unknown as { documentIdentity: string }).documentIdentity,
    );
    const initialNavigations = navigations;
    const focusPage = await context.newPage();
    await focusPage.goto("http://127.0.0.1:1420/");
    await focusPage.bringToFront();
    for (const [index, target] of [
      "https://music.youtube.com/watch?v=LkoXilp7FPY&list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg",
      "https://music.youtube.com/playlist?list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg",
      "https://music.youtube.com/watch?v=LkoXilp7FPY&list=RDAMVMLkoXilp7FPY&start_radio=1",
      "https://music.youtube.com/watch?v=LkoXilp7FPY&list=RDCLAK5uy_mix-example",
      "https://music.youtube.com/watch?v=LkoXilp7FPY",
    ].entries()) {
      command = {
        id: `open-${index}`,
        action: "transition",
        url: target,
        volume: 0.2,
        fadeMs: 600,
        pause: false,
      };
      await expect
        .poll(() => bodies.find((b) => b.acknowledged === `open-${index}`), {
          timeout: 18000,
        })
        .toBeTruthy();
      const ack = bodies.find((b) => b.acknowledged === `open-${index}`);
      expect(ack?.commandError).toBeFalsy();
      await expect
        .poll(() =>
          page.locator("audio").evaluate((e: HTMLAudioElement) => !e.paused),
        )
        .toBe(true);
      const opened = new URL(page.url());
      expect(opened.searchParams.get("v")).toBe("LkoXilp7FPY");
      // The real player may canonicalize away list IDs. Check the dispatched endpoint,
      // not equality between the requested URL and the address bar.
      expect(opened.searchParams.has("list")).toBe(false);
      const endpoint = await page.evaluate(
        () =>
          (
            window as unknown as {
              lastEndpoint: {
                watchEndpoint: { playlistId?: string; startRadio?: boolean };
              };
            }
          ).lastEndpoint,
      );
      expect(endpoint.watchEndpoint.playlistId ?? null).toBe(
        new URL(target).searchParams.get("list"),
      );
      expect(endpoint.watchEndpoint.startRadio ?? false).toBe(
        new URL(target).searchParams.get("start_radio") === "1",
      );
      const count = navigations;
      const routeCalls = await page.evaluate(
        () => (window as unknown as { routeCalls: number }).routeCalls,
      );
      expect(count).toBe(initialNavigations);
      expect(dialogs).toEqual([]);
      expect(
        await page.evaluate(
          () =>
            (window as unknown as { documentIdentity: string })
              .documentIdentity,
        ),
      ).toBe(documentIdentity);
      expect(
        await page.evaluate(
          () =>
            (window as unknown as { beforeUnloadCount: number })
              .beforeUnloadCount,
        ),
      ).toBe(0);
      // Repeated delivery/heartbeats must not restart the queue.
      await expect
        .poll(
          () => bodies.filter((b) => b.acknowledged === `open-${index}`).length,
        )
        .toBeGreaterThan(1);
      expect(navigations).toBe(count);
      expect(
        await page.evaluate(
          () => (window as unknown as { routeCalls: number }).routeCalls,
        ),
      ).toBe(routeCalls);
      expect(await focusPage.evaluate(() => document.visibilityState)).toBe(
        "visible",
      );
      expect(
        await page.locator("audio").evaluate((e: HTMLAudioElement) => e.volume),
      ).toBeCloseTo(0.2);
    }
    expect(bodies.some((b) => b.musicTransition)).toBe(true);
    // Sustain playback beyond the old 13-second deadline; no delayed cleanup pause/mute.
    const sustainedStart = Date.now();
    await expect
      .poll(
        async () => {
          const state = await page
            .locator("audio")
            .evaluate((e: HTMLAudioElement) => ({
              playing: !e.paused,
              volume: e.volume,
              muted: e.muted,
            }));
          expect(state.playing).toBe(true);
          expect(state.volume).toBeCloseTo(0.2);
          expect(state.muted).toBe(false);
          return Date.now() - sustainedStart;
        },
        { timeout: 20000, intervals: [1000] },
      )
      .toBeGreaterThan(16000);

    const audibleTabs = await worker.evaluate(async () => {
      const api = (
        globalThis as unknown as {
          chrome: {
            tabs: {
              query(q: object): Promise<
                {
                  url?: string;
                  audible?: boolean;
                  mutedInfo?: { muted: boolean };
                }[]
              >;
            };
          };
        }
      ).chrome;
      return api.tabs.query({});
    });
    const audibleMusic = audibleTabs.find((t) =>
      t.url?.startsWith("https://music.youtube.com/"),
    );
    expect(audibleMusic?.audible).toBe(true);
    expect(audibleMusic?.mutedInfo?.muted).toBe(false);
    // No video metadata: require new media/load evidence plus advancing playback.
    await page.evaluate(() => {
      Object.assign(window, { metadataMode: "load", replaceMedia: true });
    });
    command = {
      id: "replaced-media",
      action: "transition",
      url: "https://music.youtube.com/watch?v=bbbbbbbbbbb",
      volume: 0.2,
      fadeMs: 600,
    };
    await expect
      .poll(() => bodies.find((b) => b.acknowledged === "replaced-media"), {
        timeout: 16000,
      })
      .toBeTruthy();
    expect(
      bodies.find((b) => b.acknowledged === "replaced-media")?.commandError,
    ).toBeFalsy();
    expect(
      await page.locator("audio").evaluate((e: HTMLAudioElement) => e.volume),
    ).toBeCloseTo(0.2);
    expect(
      await page
        .locator("#empty-preview")
        .evaluate((e: HTMLVideoElement) => e.paused),
    ).toBe(true);

    // Player already running but identity cannot be verified: timeout restores volume,
    // reports diagnostics and must NEVER send a cleanup pause.
    await page.evaluate(() => {
      Object.assign(window, {
        metadataMode: "absent",
        replaceMedia: false,
        autoplayRoute: true,
      });
    });
    command = {
      id: "unconfirmed-playing",
      action: "transition",
      url: "https://music.youtube.com/watch?v=ccccccccccc",
      volume: 0.2,
      fadeMs: 600,
    };
    await expect
      .poll(
        () => bodies.find((b) => b.acknowledged === "unconfirmed-playing"),
        { timeout: 16000 },
      )
      .toBeTruthy();
    expect(
      bodies.find((b) => b.acknowledged === "unconfirmed-playing")
        ?.commandError,
    ).toContain("parça kimliği");
    expect(
      await page.locator("audio").evaluate((e: HTMLAudioElement) => ({
        playing: !e.paused,
        volume: e.volume,
        muted: e.muted,
      })),
    ).toEqual({ playing: true, volume: 0.2, muted: false });
    await page.evaluate(() =>
      Object.assign(window, { metadataMode: "response", autoplayRoute: false }),
    );

    // Explicit interrupt restores user volume while leaving playback paused.
    command = {
      id: "fade-pause",
      action: "transition",
      volume: 0.2,
      fadeMs: 600,
      pause: true,
    };
    await expect
      .poll(() =>
        bodies.find((b) => b.acknowledged === "fade-pause" && !b.commandError),
      )
      .toBeTruthy();
    expect(
      await page.locator("audio").evaluate((e: HTMLAudioElement) => ({
        paused: e.paused,
        volume: e.volume,
      })),
    ).toEqual({ paused: true, volume: 0.2 });
    // Preserve a user's mute separately from their nonzero volume; never remember mute as zero.
    await page.locator("audio").evaluate((e: HTMLAudioElement) => {
      e.muted = true;
    });
    command = {
      id: "muted-resume",
      action: "transition",
      volume: 0,
      fadeMs: 600,
    };
    await expect
      .poll(() =>
        bodies.find(
          (b) => b.acknowledged === "muted-resume" && !b.commandError,
        ),
      )
      .toBeTruthy();
    expect(
      await page.locator("audio").evaluate((e: HTMLAudioElement) => ({
        paused: e.paused,
        volume: e.volume,
        muted: e.muted,
      })),
    ).toEqual({ paused: false, volume: 0.2, muted: true });
    await page.locator("audio").evaluate((e: HTMLAudioElement) => {
      e.muted = false;
    });
    const before = navigations;
    command = {
      id: "reject-url",
      action: "open",
      url: "https://music.youtube.com.evil.test/watch?v=LkoXilp7FPY",
      volume: null,
    };
    await expect
      .poll(
        () => bodies.find((b) => b.acknowledged === "reject-url")?.commandError,
      )
      .toBeTruthy();
    expect(navigations).toBe(before);
    command = {
      id: "cancel-open",
      action: "transition",
      fadeMs: 600,
      url: "https://music.youtube.com/playlist?list=PLblocked",
      volume: null,
    };
    await expect.poll(() => page.url()).toContain("PLblocked");
    command = null; // The Rust bridge clears the lease on cancellation.
    await expect
      .poll(
        () =>
          bodies.find((b) => b.acknowledged === "cancel-open")?.commandError,
      )
      .toBeTruthy();
    await expect
      .poll(() =>
        page.locator("audio").evaluate((e: HTMLAudioElement) => e.paused),
      )
      .toBe(true);
    expect(
      await page.locator("audio").evaluate((e: HTMLAudioElement) => e.volume),
    ).toBeCloseTo(0.2);
    const musicTabs = await worker.evaluate(async () => {
      const api = (
        globalThis as unknown as {
          chrome: {
            tabs: {
              query(
                query: object,
              ): Promise<{ url?: string; mutedInfo?: { muted: boolean } }[]>;
            };
          };
        }
      ).chrome;
      return api.tabs.query({});
    });
    expect(
      musicTabs.find((t) => t.url?.includes("PLblocked"))?.mutedInfo?.muted,
    ).toBe(false);
    // If the site's router disappears, fail visibly. Never fall back to hard navigation.
    await page.evaluate(() => document.querySelector("ytmusic-app")?.remove());
    command = {
      id: "missing-router",
      action: "open",
      url: "https://music.youtube.com/watch?v=LkoXilp7FPY",
      volume: null,
    };
    await expect
      .poll(
        () =>
          bodies.find((b) => b.acknowledged === "missing-router")?.commandError,
      )
      .toContain("yönlendirmesi");
    expect(navigations).toBe(initialNavigations);
    expect(dialogs).toEqual([]);
    expect(await focusPage.evaluate(() => document.visibilityState)).toBe(
      "visible",
    );
    // Positive control: this same document really does block hard reloads.
    // The listener dismisses the dialog so the fixture remains intact.
    await page.evaluate(() => setTimeout(() => location.reload(), 0));
    await expect.poll(() => dialogs).toEqual(["beforeunload"]);
  } finally {
    await context.close();
    await new Promise<void>((ok) => server.close(() => ok()));
    await rm(profile, { recursive: true, force: true });
  }
});

test("replacing the extension files and restarting the browser runs the new background script", async () => {
  test.setTimeout(60000);
  const directory = await mkdtemp(join(tmpdir(), "music-optimizer-update-"));
  const extension = join(directory, "extension");
  const install = async (release: string, older: boolean) => {
    await cp(resolve("browser-extension"), extension, { recursive: true });
    const background = join(extension, "background.js");
    // No fixture may reach the bridge of a running desktop app.
    await writeFile(
      background,
      (await readFile(background, "utf8")).replaceAll("127.0.0.1:43827", "127.0.0.1:9") +
        `\nglobalThis.release = "${release}";\n`,
    );
    if (older) {
      const path = join(extension, "manifest.json");
      const manifest = await readFile(path, "utf8");
      await writeFile(path, manifest.replaceAll(JSON.parse(manifest).version, "0.0.1"));
    }
  };
  const running = async () => {
    const context = await chromium.launchPersistentContext(join(directory, "user-data"), {
      channel: "chromium",
      headless: true,
      args: [`--disable-extensions-except=${extension}`, `--load-extension=${extension}`],
    });
    try {
      const worker = context.serviceWorkers()[0] || (await context.waitForEvent("serviceworker"));
      return await worker.evaluate(() => (globalThis as any).release);
    } finally {
      await context.close();
    }
  };
  try {
    await install("old", true);
    expect(await running()).toBe("old");
    await install("new", false);
    expect(await running()).toBe("new");
  } finally {
    await rm(directory, { recursive: true, force: true });
  }
});
