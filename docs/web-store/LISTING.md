# Chrome Web Store: Deskody Bridge

[Geliştirici paneline](https://chrome.google.com/webstore/devconsole) girilecek her şey burada. Kutulardaki
metinleri olduğu gibi kopyalayın. Ad ve kısa açıklama paketten okunur.

## Göndermeden önce

1. `PRIVACY.md` GitHub'da `main` dalında olmalı; panel bu adresi ister.
2. Paketi oluşturun: `npm run extension:store`. Yüklenecek dosya
   `dist-extensions/Deskody-Bridge-<sürüm>-Web-Store.zip`. GitHub sürümündeki ZIP mağazaya uymaz.
3. Geliştirici hesabını açın, kayıt ücretini ödeyin, e-postanızı doğrulayın ve Google hesabınızda iki adımlı
   doğrulamayı etkinleştirin. Bu e-posta mağazada görünebilir; ayrı bir adres kullanabilirsiniz.
4. Panelde **New item** (Yeni öğe) ile ZIP'i yükleyin, sonra aşağıdaki sekmeleri doldurun.

## Store listing (Mağaza girişi)

- **Category:** Tools (Araçlar)
- **Language:** English. Türkçe için dili değiştirip Türkçe metni ve görselleri ekleyin.
- **Store icon:** `browser-extension/icons/128.png`
- **Screenshots:** İngilizce `en-1.png`, `en-2.png`, `en-3.png`; Türkçe `tr-1.png`, `tr-2.png`, `tr-3.png`
- **Small promo tile:** `promo-440x280.png`
- **Homepage URL:** `https://github.com/ByRock010/Deskody`
- **Support URL:** `https://github.com/ByRock010/Deskody/issues`
- **Mature content:** Hayır

Görsellerdeki panel uygulamanın gerçek panelidir; şarkılar, sanatçılar ve kapaklar uydurmadır.

### Description — English

```text
Deskody Bridge connects your browser to Deskody, a free desktop app that plays the right music for what you are doing. The extension needs the app and does nothing without it.

WHAT YOU CAN DO
• Set music rules for websites: for example, play your focus playlist on your documentation site and pause it while another tab plays sound.
• Control YouTube Music from the Mac menu bar or notch: play, pause, skip, seek, like, repeat and shuffle.
• See your queue, suggested songs, playlists and lyrics, and play, reorder or remove upcoming songs.
• Your YouTube Music tab stays where it is. Nothing jumps to the front.

HOW TO START
1. Install Deskody from https://github.com/ByRock010/Deskody/releases/latest
2. In Deskody, open Settings, turn on the browser bridge and show the pairing key.
3. Click the extension's icon, paste the key and choose “Agree and connect”.
4. For music control, keep a music.youtube.com tab open.

YOUR DATA
The extension shares the address and title of the tab you are using, whether another tab plays sound, and what plays in YouTube Music. It shares them only with the Deskody app on your own computer. Queries in addresses are removed, and incognito tabs are never shared. There is no server, account, advertising or analytics.

GOOD TO KNOW
• Deskody is made for macOS 12 or later.
• Pair one browser profile at a time.
• YouTube Music can change its page at any time, and some controls may then need an update.

Deskody is an independent project. It is not affiliated with Google or YouTube.
```

### Description — Türkçe

```text
Deskody Bridge, tarayıcınızı Deskody'ye bağlar. Deskody, yaptığınız işe uygun müziği çalan ücretsiz bir masaüstü uygulamasıdır. Eklenti bu uygulamayla çalışır, tek başına bir şey yapmaz.

NELER YAPABİLİRSİNİZ?
• Siteler için müzik kuralı koyun: örneğin belgelerinizi okurken odak listeniz çalsın, başka bir sekmede ses varken dursun.
• YouTube Music'i Mac menü çubuğundan veya çentikten yönetin: çalın, duraklatın, geçin, sarın, beğenin, tekrarlayın, karıştırın.
• Sıranızı, önerilen şarkıları, çalma listelerinizi ve sözleri görün; sıradaki şarkıları çalın, taşıyın veya çıkarın.
• YouTube Music sekmeniz yerinde kalır, hiçbir pencere öne gelmez.

NASIL BAŞLANIR?
1. Deskody'yi kurun: https://github.com/ByRock010/Deskody/releases/latest
2. Deskody'de Ayarlar'ı açın, tarayıcı köprüsünü etkinleştirip eşleştirme anahtarını gösterin.
3. Eklentinin simgesine tıklayın, anahtarı yapıştırın ve “Kabul et ve bağlan”ı seçin.
4. Müzik kontrolü için bir music.youtube.com sekmesini açık tutun.

VERİLERİNİZ
Eklenti; kullandığınız sekmenin adresini ve başlığını, başka bir sekmede ses çalıp çalmadığını ve YouTube Music'te çalanı paylaşır. Bunları yalnızca kendi bilgisayarınızdaki Deskody uygulamasıyla paylaşır. Adreslerdeki sorgular çıkarılır, gizli sekmeler hiçbir zaman paylaşılmaz. Sunucu, hesap, reklam veya kullanım ölçümü yoktur.

BİLMENİZ GEREKENLER
• Deskody, macOS 12 ve sonrası için hazırlanmıştır.
• Aynı anda tek tarayıcı profili eşleştirilebilir.
• YouTube Music sayfasını değiştirebilir; bu durumda bazı kontroller güncelleme gerektirebilir.

Deskody bağımsız bir projedir. Google veya YouTube ile bağlantısı yoktur.
```

## Privacy practices (Gizlilik uygulamaları)

**Single purpose**

```text
Connects the browser to the Deskody desktop app on the same computer, so that the user's music follows the website they are using and YouTube Music can be controlled from Deskody.
```

**Permission justification: tabs**

```text
Deskody applies music rules that the user sets for websites. For this the extension reads the address and title of the active tab when it changes, and whether another tab is playing sound, so that music can pause meanwhile. It also finds the open YouTube Music tab to control it. Queries, fragments and credentials are removed from addresses, and incognito tabs are ignored.
```

**Permission justification: storage**

```text
Stores the pairing key that the user enters on the settings page. Session storage keeps the state of the connection and of the last command, so that a command is not carried out twice after the service worker restarts.
```

**Permission justification: alarms**

```text
Wakes the service worker every 30 seconds if Chrome has stopped it, so that the connection to the desktop app is restored.
```

**Host permission justification** (`http://127.0.0.1:43827/*`, `https://music.youtube.com/*`)

```text
127.0.0.1:43827 is the Deskody app on the user's own computer, the only address the extension sends data to. music.youtube.com is where content scripts read what is playing and carry out the player commands the user gives in Deskody. The extension runs on no other site.
```

**Remote code:** No, I am not using remote code.

**Data usage** — işaretlenecekler:

- **Authentication information:** eşleştirme anahtarı saklanır.
- **Web history:** kullanılan sekmenin adresi ve başlığı.
- **Website content:** YouTube Music'te çalan şarkı, sıra, listeler, öneriler ve sözler.

Google, veri bilgisayardan çıkmasa da bildirilmesini istiyor. Diğer türleri işaretlemeyin. Alttaki üç beyanın
hepsi doğrudur: veriler satılmaz, amaç dışında kullanılmaz ve kredi değerlendirmesinde kullanılmaz.

**Privacy policy URL**

```text
https://github.com/ByRock010/Deskody/blob/main/PRIVACY.md
```

## Distribution (Dağıtım)

- **Visibility:** ilk yayın için **Unlisted**; yalnızca bağlantıyı bilen kurar. Sonra **Public** yapılabilir.
- **Regions:** All regions
- **Trader:** AB için sorulur. Beyan size aittir; ticari amaçla yayımlamıyorsanız “non-trader” seçilir.

## Test instructions (İnceleyen için)

```text
The extension needs the free Deskody app (macOS 12 or later). No account is needed for pairing.

1. Download Deskody_macOS_universal.dmg from https://github.com/ByRock010/Deskody/releases/latest and move Deskody to Applications.
2. Open Deskody. It is notarized by Apple; confirm the question macOS asks on the first launch.
3. In Deskody, open Settings, turn on the browser bridge, save, and show the pairing key.
4. Click the extension's icon. The settings page explains what is shared. Paste the key and choose "Agree and connect". The status changes to "Connected".
5. Website rule: in Deskody, add a rule for a website and open that site. Deskody shows the rule as active.
6. Player: open https://music.youtube.com, start a song, and choose YouTube Music as the music source in Deskody. Play, pause and skip work from the menu bar.

Without the app, the settings page says that Deskody cannot be reached, and the extension sends no data. All data goes to http://127.0.0.1:43827 on the same computer. The app must first prove with an HMAC over a fresh nonce that it knows the key.
```

## Yayımlandıktan sonra

- Mağaza adresi: `https://chromewebstore.google.com/detail/ckiclljanaepofdchcdbpfcgdhcepocg`
- Mağaza eklentiye yeni bir kimlik verir. ZIP ile kurmuş olanlar eskisini kaldırıp mağazadakini bir kez yeniden
  eşleştirmeli; ikisi aynı anda açık kalmamalı.
- 0.1.22, 2027-01-01'de yayında göründü. README'ler ve uygulamadaki **Eklentiyi ekle** düğmesi (0.1.26'dan itibaren)
  mağaza sayfasını açar; `?hl=tr` ve `?hl=en` sayfanın dilini belirler.
- Yeni bir eklenti sürümü için `manifest.json` sürümünü yükseltip yeni ZIP'i aynı öğeye yükleyin.

## Bilinen riskler

- Eklenti, YouTube Music sayfasının belgelenmemiş iç arayüzünü kullanır. Google bunu reddedebilir veya sayfayı
  değiştirerek bozabilir.
- 31 Aralık 2026'da gönderilen test talimatları uygulamanın henüz Apple onaylı olmadığını söylüyor; 0.1.26 onaylı.
- Mağaza paketi Chromium'da yüklendi; mağazanın kendi denetimi ancak yükleyince görülür.
