import { useState } from "react";
import type { ReactNode } from "react";
import { Check, Disc3, Music2, RefreshCw, X } from "lucide-react";
import { version as appVersion } from "../package.json";
import { api, desktop } from "./bridge";
import { t, useLanguage } from "./i18n";
import { LoginStartRow } from "./LoginStartRow";
import { Bars, Cover } from "./RuleArt";
import { Toggle } from "./Toggle";
import {
  notchBrowsers,
  type NotchChange,
  type Settings,
  type Snapshot,
  type UpdateStatus,
} from "./types";

const sections = {
  source: "Müzik kaynağı",
  notch: "Notch",
  behaviour: "Davranış",
  browser: "Tarayıcı",
  permissions: "İzinler",
  general: "Genel",
} as const;
export type Section = keyof typeof sections;

export function SettingsPage({
  snapshot,
  draft,
  section,
  busy,
  dirty,
  update,
  onSection,
  onUpdate,
  onNotice,
  change,
  changeNotch,
  changeLanguage,
  execute,
}: {
  snapshot: Snapshot;
  draft: Settings;
  section: Section;
  busy: boolean;
  dirty: boolean;
  update: UpdateStatus | null;
  onSection: (section: Section) => void;
  onUpdate: (status: UpdateStatus | null) => void;
  onNotice: (message: string) => void;
  change: (patch: Partial<Settings>) => void;
  changeNotch: (change: NotchChange) => Promise<void>;
  changeLanguage: (language: "en" | "tr") => Promise<void>;
  execute: (work: () => Promise<unknown>, success?: string) => Promise<boolean>;
}) {
  const language = useLanguage();
  const [token, setToken] = useState("");
  const { status, permissions, players, settings } = snapshot;
  const mac = permissions.platform === "macOS" || !desktop;
  const supportsLiveAudio =
    !desktop ||
    permissions.capabilities.some(
      (c) => c.name === "Çubukları müzikle eşleştir" && c.available,
    );
  const shown = (Object.keys(sections) as Section[]).filter(
    (id) => id !== "notch" || mac,
  );
  const body: ReactNode = (
    <>
      {section === "source" && (
        <>
          <div className="provider-options">
            <button
              aria-pressed={draft.provider === "spotify"}
              className={
                draft.provider === "spotify"
                  ? "provider selected-provider"
                  : "provider"
              }
              onClick={() => change({ provider: "spotify", targetPlayer: "" })}
            >
              <Disc3 size={24} aria-hidden="true" />
              <div>
                <strong>Spotify</strong>
                <span>{t("Yerel uygulama kontrolü")}</span>
              </div>
              {draft.provider === "spotify" && (
                <Check size={19} aria-hidden="true" />
              )}
            </button>
            <button
              aria-pressed={draft.provider === "system"}
              className={
                draft.provider === "system"
                  ? "provider selected-provider"
                  : "provider"
              }
              onClick={() => change({ provider: "system" })}
            >
              <Music2 size={24} aria-hidden="true" />
              <div>
                <strong>{t("Diğer oynatıcılar")}</strong>
                <span>YouTube Music, Apple Music, MPRIS</span>
              </div>
              {draft.provider === "system" && (
                <Check size={19} aria-hidden="true" />
              )}
            </button>
          </div>
          {(draft.provider === "system" || draft.spotifyWeb) && (
            <label className="field">
              {t("Kontrol edilecek oynatıcı")}{" "}
              <select
                value={draft.targetPlayer}
                onChange={(e) => change({ targetPlayer: e.target.value })}
              >
                <option value="">{t("Oynatıcı seçin")}</option>
                {players.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name}
                  </option>
                ))}
                {draft.provider === "system" &&
                  !players.some(
                    (p) => p.id === "browser:music.youtube.com",
                  ) && (
                    <option value="browser:music.youtube.com">
                      YouTube Music
                    </option>
                  )}
                {draft.targetPlayer &&
                  !players.some((p) => p.id === draft.targetPlayer) &&
                  draft.targetPlayer !== "browser:music.youtube.com" && (
                    <option value={draft.targetPlayer}>
                      {draft.targetPlayer} {t("(çevrimdışı)")}
                    </option>
                  )}
              </select>
            </label>
          )}
          {draft.provider === "spotify" && (
            <>
              <div className="setting-row">
                <div>
                  <strong>Spotify Web API</strong>
                  <p>
                    {t(
                      "Windows'ta bağlantıdan müzik başlatma ve tüm platformlarda Spotify Connect.",
                    )}
                  </p>
                </div>
                <Toggle
                  label="Spotify Web API"
                  checked={draft.spotifyWeb}
                  onChange={(spotifyWeb) =>
                    change({ spotifyWeb, targetPlayer: "" })
                  }
                />
              </div>
              {draft.spotifyWeb && (
                <>
                  <label className="field">
                    Spotify Developer Client ID
                    <input
                      value={draft.spotifyClientId}
                      maxLength={32}
                      spellCheck={false}
                      placeholder={t("32 karakterlik Client ID")}
                      onChange={(e) =>
                        change({ spotifyClientId: e.target.value.trim() })
                      }
                    />
                    <small>
                      {t("Developer Dashboard'da Redirect URI:")}{" "}
                      <code>http://127.0.0.1:43828/callback</code>
                    </small>
                  </label>
                  <p className="helper">
                    {t(
                      "Premium üyelik ve Developer uygulama erişimi gerekir. Önce ayarları kaydet, hesabını bağla, ardından bu bilgisayarın Spotify cihazını seç. Anahtarlar sistemin güvenli deposunda tutulur.",
                    )}
                  </p>
                  <div className="permission-actions">
                    <button
                      className="button secondary"
                      disabled={
                        !desktop || busy || dirty || !draft.spotifyClientId
                      }
                      onClick={() =>
                        void execute(
                          () => api.spotify(),
                          t("Spotify hesabı bağlandı. Cihazını seçip kaydet."),
                        )
                      }
                    >
                      {t("Spotify hesabını bağla")}
                    </button>
                    <button
                      className="text-button"
                      disabled={!desktop || busy || !draft.spotifyClientId}
                      onClick={() =>
                        void execute(
                          () => api.spotify(true),
                          t("Spotify bağlantısı kaldırıldı"),
                        )
                      }
                    >
                      {t("Bağlantıyı kaldır")}
                    </button>
                  </div>
                </>
              )}
            </>
          )}
          <p className="helper">
            {t(
              "Oynatıcı açık olmalı. Liste seçimi, sağlayıcının desteğine bağlıdır. Mevcut müzik seçeneği açık oturumu devam ettirir.",
            )}
          </p>
          <div className="setting-row">
            <div>
              <strong>{t("Manuel medya tuşu")}</strong>
              <p>{t("Sistemin o anki medya hedefine Play/Pause gönderir.")}</p>
            </div>
            <button
              className="button secondary"
              disabled={!desktop || busy}
              onClick={() => void execute(() => api.media("mediaKey"))}
            >
              {t("Gönder")}
            </button>
          </div>
          <button
            className="text-button"
            disabled={busy}
            onClick={() => void execute(api.refresh)}
          >
            {t("Oynatıcıları yenile")}
          </button>
        </>
      )}
      {section === "notch" && (
        <>
          <div
            className={`notch-picture ${settings.notchEnabled ? "" : "notch-off"}`}
            aria-hidden="true"
          >
            <span>
              {settings.notchNowPlaying && (
                <>
                  <Cover image={status.player?.artwork} />
                  <Bars />
                </>
              )}
            </span>
          </div>

          <div className="setting-row">
            <div>
              <strong>{t("Notch üzerinde hızlı kontrol")}</strong>
              <p>{t("Fareyi çentiğe götürünce açılır.")}</p>
            </div>
            <Toggle
              label="Deskody Notch"
              checked={settings.notchEnabled ?? true}
              disabled={busy}
              onChange={(enabled) =>
                void changeNotch({ kind: "notch", enabled })
              }
            />
          </div>
          <div className="setting-row">
            <div>
              <strong>{t("Kapalı notch’ta çalan müziği göster")}</strong>
              <p>
                {t(
                  "Kapak ve oynatma göstergesini çentiğin yanında göster. Kapatsan da fareyle açılan kontroller çalışır.",
                )}
              </p>
            </div>
            <Toggle
              label={t("Kapalı notch’ta çalan müziği göster")}
              checked={settings.notchNowPlaying ?? true}
              disabled={busy || !(settings.notchEnabled ?? true)}
              onChange={(enabled) =>
                void changeNotch({ kind: "notchNowPlaying", enabled })
              }
            />
          </div>
          <div className="setting-row">
            <div>
              <strong>{t("Çubukları müzikle eşleştir")}</strong>
              <p>
                {t(
                  "Baslardan tizlere yedi frekans bandını gösterir. macOS 14.2+ ve sistem sesi izni gerekir. Ses kaydedilmez.",
                )}
              </p>
              {settings.spotifyWeb && settings.provider === "spotify" && (
                <p>
                  {t("Canlı gösterge için yerel Spotify uygulamasını seç.")}
                </p>
              )}
            </div>
            <Toggle
              label={t("Çubukları müzikle eşleştir")}
              checked={settings.notchLiveAudio ?? false}
              disabled={
                busy ||
                !(settings.notchEnabled ?? true) ||
                !(settings.notchNowPlaying ?? true) ||
                (!supportsLiveAudio && !settings.notchLiveAudio)
              }
              onChange={(enabled) =>
                void changeNotch({ kind: "notchLiveAudio", enabled })
              }
            />
          </div>
          {settings.notchLiveAudio &&
            settings.provider === "system" &&
            settings.targetPlayer === "browser:music.youtube.com" && (
              <label className="field">
                {t("YouTube Music tarayıcısı")}
                <select
                  aria-label={t("YouTube Music tarayıcısı")}
                  value={settings.notchBrowser ?? ""}
                  disabled={
                    busy || !settings.notchEnabled || !settings.notchNowPlaying
                  }
                  onChange={(e) =>
                    void changeNotch({
                      kind: "notchBrowser",
                      browser: (e.target.value ||
                        null) as Settings["notchBrowser"],
                    })
                  }
                >
                  <option value="">{t("Tarayıcı seç")}</option>
                  {Object.entries(notchBrowsers).map(([id, name]) => (
                    <option key={id} value={id}>
                      {name}
                    </option>
                  ))}
                </select>
                <small>
                  {t(
                    "Deskody Bridge ile eşleştirdiğin tarayıcıyı seç. Diğer sekmelerin sesi de çubukları etkileyebilir.",
                  )}
                </small>
              </label>
            )}
          <div className="setting-row">
            <div>
              <strong>{t("Tam ekran uygulamalarda göster")}</strong>
              <p>
                {t(
                  "Tam ekran uygulamaların üzerinde de görünür. Kapatırsan yalnızca masaüstünde kalır.",
                )}
              </p>
            </div>
            <Toggle
              label={t("Tam ekran uygulamalarda göster")}
              checked={settings.notchFullscreen ?? true}
              disabled={busy || !(settings.notchEnabled ?? true)}
              onChange={(enabled) =>
                void changeNotch({ kind: "notchFullscreen", enabled })
              }
            />
          </div>
          <small>
            {t(
              "Otomatik kaydedilir. Çentiksiz ekranlarda üst ortada görünür. Hareketi Azalt ayarına uyar.",
            )}
          </small>
        </>
      )}
      {section === "behaviour" && (
        <>
          <div className="setting-row">
            <div>
              <strong>{t("Başka medya çalarken duraklat")}</strong>
              <p>{t("Seçili müzik oynatıcısı algılamanın dışında tutulur.")}</p>
            </div>
            <Toggle
              label={t("Diğer medya koruması")}
              checked={draft.pauseOnOtherAudio}
              onChange={(pauseOnOtherAudio) => change({ pauseOnOtherAudio })}
            />
          </div>
          {(permissions.platform === "macOS" || !desktop) && (
            <div className="setting-row">
              <div>
                <strong>{t("Ekran kilitlenince duraklat")}</strong>
                <p>
                  {t(
                    "Kilidi açınca müzik kaldığı yerden sürer. Kilitliyken kendin başlattığın müzik durmaz.",
                  )}
                </p>
              </div>
              <Toggle
                label={t("Ekran kilitlenince duraklat")}
                checked={draft.pauseOnLock ?? false}
                onChange={(pauseOnLock) => change({ pauseOnLock })}
              />
            </div>
          )}
          <label className="range-field">
            <span>
              {t("Yumuşak geçiş")} <b>{draft.fadeMs} ms</b>
            </span>
            <input
              type="range"
              min="0"
              max="3000"
              step="100"
              value={draft.fadeMs}
              onChange={(e) => change({ fadeMs: Number(e.target.value) })}
            />
            <small>
              {t("Oynatıcı ses kontrolünü destekliyorsa uygulanır.")}
            </small>
          </label>
          <div className="field-grid">
            <label className="field">
              {t("Algılama aralığı")}{" "}
              <select
                value={draft.pollMs}
                onChange={(e) => change({ pollMs: Number(e.target.value) })}
              >
                {[750, 1000, 1500, 2000, 3000, 5000, 10000].map((n) => (
                  <option key={n} value={n}>
                    {n / 1000} {t("saniye")}
                  </option>
                ))}
              </select>
            </label>
            <label className="field">
              {t("Bağlamın sabit kalma süresi")}{" "}
              <select
                value={draft.settleMs}
                onChange={(e) => change({ settleMs: Number(e.target.value) })}
              >
                {[500, 1000, 2000, 3000, 5000, 10000, 15000].map((n) => (
                  <option key={n} value={n}>
                    {n / 1000} {t("saniye")}
                  </option>
                ))}
              </select>
            </label>
          </div>
        </>
      )}
      {section === "browser" && (
        <>
          <p className="state">
            <span
              className={`dot ${status.bridgeConnected ? "" : "neutral"}`}
            />
            {status.bridgeConnected ? t("Bağlı") : t("Bağlı değil")}
          </p>

          <div className="setting-row">
            <div>
              <strong>{t("Tarayıcıya bağlan")}</strong>
              <p>
                {t("Firefox/Chromium sekmeleri ve YouTube Music kontrolü.")}
              </p>
            </div>
            <Toggle
              label={t("Tarayıcı köprüsü")}
              checked={draft.browserBridge}
              onChange={(browserBridge) => change({ browserBridge })}
            />
          </div>
          <ol className="setup-steps">
            <li>
              <button
                className="text-button"
                disabled={!desktop || busy}
                onClick={() => void execute(api.openExtensionPage)}
              >
                {t("Eklentiyi ekle")}
              </button>{" "}
              {t(
                "Chrome Web Mağazası açılır. Chrome, Edge veya Brave gerekir.",
              )}
            </li>
            <li>
              {t(
                "Bu ayarı kaydet. Eşleştirme anahtarını eklentinin ayarlarına yapıştır.",
              )}
            </li>
            <li> {t("Müzik kaynağı olarak YouTube Music’i seç.")} </li>
          </ol>
          <button
            className="button secondary"
            disabled={!desktop || busy}
            onClick={() =>
              void execute(async () => setToken(await api.token()))
            }
          >
            {t("Eşleştirme anahtarını göster")}
          </button>
          {token && (
            <div className="token-display">
              <input
                aria-label={t("Eşleştirme anahtarı")}
                readOnly
                value={token}
                onFocus={(e) => e.target.select()}
              />
              <button
                className="text-button"
                onClick={() =>
                  void execute(
                    () => navigator.clipboard.writeText(token),
                    t("Anahtar kopyalandı"),
                  )
                }
              >
                {t("Kopyala")}
              </button>
              <button
                className="text-button"
                disabled={busy}
                onClick={() =>
                  void execute(
                    async () => setToken(await api.renewToken()),
                    t(
                      "Yeni anahtar hazır. Eski anahtar artık çalışmaz; yenisini eklentinin ayarlarına yapıştır.",
                    ),
                  )
                }
              >
                {t("Yeni anahtar oluştur")}
              </button>
              <button
                className="icon-button"
                aria-label={t("Anahtarı gizle")}
                onClick={() => setToken("")}
              >
                <X size={14} />
              </button>
            </div>
          )}
          <p className="helper">
            {t("Yalnızca bu bilgisayara bağlanır. Gizli sekmeler paylaşılmaz.")}
          </p>
        </>
      )}
      {section === "permissions" && (
        <>
          <div className="setting-row">
            <div>
              <strong>{t("Erişilebilirlik / pencere algılama")}</strong>
              <p>
                {permissions.accessibility
                  ? t("Yerel pencere algılama kullanılabilir.")
                  : t(
                      permissions.platform === "macOS"
                        ? "Pencere ve dosya bağlamı için izin gerekiyor. Sistem Ayarları’nda açık görünüyorsa güncellemeden sonra geçersiz kalmıştır: İzin ver’e basın ve Deskody’yi listede yeniden açın."
                        : "Pencere ve dosya bağlamı için izin gerekiyor.",
                    )}
              </p>
            </div>
            {permissions.accessibility ? (
              <Check className="success-icon" size={20} />
            ) : (
              <button
                className="button secondary"
                disabled={!desktop || busy}
                onClick={() =>
                  void execute(() => api.permission("accessibility"))
                }
              >
                {t("İzin ver")}
              </button>
            )}
          </div>
          <p className="helper">{t(permissions.automation)}</p>
          <div className="permission-actions">
            <button
              className="text-button"
              disabled={!desktop || busy}
              onClick={() =>
                void execute(
                  () => api.permission("automation"),
                  t("İzin kontrolü tamamlandı"),
                )
              }
            >
              {t("Spotify erişimini kontrol et")}
            </button>
            <button
              className="text-button"
              disabled={!desktop || busy}
              onClick={() => void execute(() => api.permission("settings"))}
            >
              {t("Sistem ayarları")}
            </button>
          </div>
          {permissions.capabilities.map((c) => (
            <div className="capability" key={t(c.name)}>
              <span className={`dot ${c.available ? "" : "neutral"}`} />
              <div>
                <strong>{t(c.name)}</strong>
                <p>{t(c.detail)}</p>
              </div>
              <span>{c.available ? t("Destekleniyor") : t("Kısıtlı")}</span>
            </div>
          ))}
        </>
      )}
      {section === "general" && (
        <>
          <label className="field">
            {t("Uygulama dili")}
            <select
              value={language}
              disabled={busy}
              onChange={(e) =>
                void changeLanguage(e.target.value as "en" | "tr")
              }
            >
              <option value="en">English</option>
              <option value="tr">Türkçe</option>
            </select>
            <small>{t("Dil seçimin otomatik kaydedilir.")}</small>
          </label>
          {update && (
            <>
              <div className="setting-row version-row">
                <div>
                  <strong>Deskody {appVersion}</strong>
                  <p>
                    {t(
                      "Yeni sürümler GitHub’dan otomatik denetlenir. Sen istemeden kurulmaz.",
                    )}
                  </p>
                </div>
                <button
                  className="button secondary"
                  disabled={busy || update.phase !== "idle"}
                  onClick={() =>
                    void execute(async () => {
                      const next = await api.checkUpdate();
                      onUpdate(next);
                      if (!next?.version) onNotice("Deskody güncel.");
                    })
                  }
                >
                  <RefreshCw size={14} /> {t("Güncellemeleri denetle")}
                </button>
              </div>
              <LoginStartRow />
            </>
          )}
          {!update && <p className="version">Deskody {appVersion}</p>}
        </>
      )}
    </>
  );
  return (
    <div className="settings">
      <nav className="settings-index" aria-label={t("Ayar bölümleri")}>
        {shown.map((id) => (
          <button
            key={id}
            aria-current={id === section || undefined}
            onClick={() => onSection(id)}
          >
            {t(sections[id])}
          </button>
        ))}
      </nav>
      <div className="settings-body">
        <h2>{t(sections[section])}</h2>
        {body}
      </div>
    </div>
  );
}
