# Deskody

[English](README.md) | **Türkçe**

Tauri v2 + Rust + React/TypeScript ile geliştirilmiş, macOS öncelikli menü çubuğu uygulaması. Aktif uygulama, dosya ve tarayıcı bağlamından müzik kuralları üretir. Pencereyi kapatmak uygulamayı gizler; menü çubuğundaki **Çıkış** tamamen kapatır.

## macOS için indir

Apple Silicon ve Intel Mac’ler için [Deskody 0.1.23 Universal DMG](https://github.com/ByRock010/Deskody/releases/download/v0.1.23/Deskody_macOS_universal.dmg) dosyasını indirin. DMG’yi açın, **Deskody** simgesini **Uygulamalar** klasörüne sürükleyin ve oradan çalıştırın. macOS ilk açılışı engellerse [Apple’ın noter onayı olmayan uygulamalar için açılış adımlarını](https://support.apple.com/tr-tr/102445) izleyin.

YouTube Music için isteğe bağlı [Chromium tarayıcıları için Deskody Bridge 0.1.16 ZIP](https://github.com/ByRock010/Deskody/releases/download/v0.1.23/Deskody-Bridge-0.1.16-Chromium.zip) dosyasını indirin. ZIP’i açın, **Deskody Bridge** klasörünü tarayıcının eklenti yöneticisinden yükleyin ve [eşleştirme adımlarını](#tarayıcı-eklentisi) izleyin.

## Güncelleme

macOS’ta 0.1.20’den sonraki sürümler kendini günceller. Deskody açıldıktan kısa süre sonra ve altı saatte bir GitHub’da yeni sürüm olup olmadığına bakar. Varsa ana pencerede ve menü çubuğundaki menüde gösterir. **Güncelle** yeni sürümü indirir, doğrular, kurar ve Deskody’yi yeniden açar. Ayarlar ve eşleştirme korunur; sen istemeden hiçbir şey kurulmaz. **Ayarlar → Güncellemeleri denetle** hemen bakar.

0.1.20 ve önceki sürümlerde son bir kez DMG ile kurulum gerekir. macOS güncellemeden sonra izinleri yeniden isteyebilir. Deskody Bridge ayrıca güncellenir.

## Mac açılınca başlatma

macOS 13 ve üzerinde **Ayarlar → Mac açılınca başlat** seçeneğini açın ya da tanıtımın son adımında seçin. Oturum açtığınızda Deskody arka planda başlar, penceresi açılmaz. Varsayılan olarak kapalıdır. macOS bu tercihi **Sistem Ayarları → Genel → Giriş Öğeleri** listesinde tutar; oradan kapatırsanız yeniden açmak için de orayı kullanın.

## Dil

Deskody ilk açılışta **İngilizce** başlar; tanıtımın ilk ekranında **Türkçe** seçebilirsiniz. Sonradan **Settings → Language → App language** bölümünden **Türkçe** seçebilirsiniz. Türkçe arayüzde bu alan **Ayarlar → Dil → Uygulama dili** olarak görünür.

Dil seçimi hemen kaydedilir; sonraki açılışlarda hatırlanır. Ana pencere ve menü çubuğundaki hızlı kontroller birlikte güncellenir. Dil değiştirmek çalan müziği veya kaydedilmemiş diğer ayarları etkilemez. Kendi kural adlarınız, uygulama adları ve parça bilgileri çevrilmez. Önceki sürümlerde dil seçimi olmayan ayarlar İngilizce ile açılır; mevcut kurallar korunur.

Bu README’nin üstündeki **English / Türkçe** bağlantıları, GitHub’da iki dil arasında geçiş yapar.

## Çalıştırma

Gerekenler: Node.js 22+, Rust 1.91+, işletim sisteminiz için [Tauri önkoşulları](https://v2.tauri.app/start/prerequisites/).

```sh
npm ci
npm run desktop
```

Yalnızca arayüzü görmek için `npm run dev`. Web önizlemesi müzik kontrol etmez; taslak kuralları kendi `localStorage` alanına kaydeder.

`scripts/run.mjs`, standart Rust kurulumunu PATH'te bulur. macOS'ta kurulu Command Line Tools'u kullanır; açıkça verilen `DEVELOPER_DIR` değerine dokunmaz. Projede `.tools/cargo` önbelleği varsa kullanır; temiz kurulumlarda normal Cargo önbelleği geçerlidir.

## İlk kullanım

Deskody ilk kurulumda kısa bir tanıtım açar: müzik kaynağını seçer, bir uygulamaya şarkı verir ve denersiniz. macOS'ta ardından izinleri (pencere ve dosya adı, tarayıcı sekmesi, canlı çentik çubukları) tek tek sunar, ne işe yaradıklarını gösterir; istediğinizi atlayabilirsiniz. Yarıda kapatırsanız sonraki açılışta yeniden gelir; bitirince veya atlayınca bir daha çıkmaz. Güncellemelerde görünmez. Orada kural kaydetmek otomasyonu açar ve hazır kuralları kapatır. Her şeyi kendiniz de ayarlayabilirsiniz:

1. Spotify masaüstü uygulamasını açıp bir parça seçin.
2. **Ayarlar → Sistem izinleri** bölümünden macOS Erişilebilirlik iznini verin. Spotify/tarayıcı erişiminde macOS Automation onayını tamamlayın. İzin değişince **Yenile** düğmesini kullanın. Güncellemeden sonra izin açık göründüğü hâlde çalışmıyorsa aynı bölümde **İzin ver**’e basıp Deskody’yi listede yeniden açın. macOS bazen uygulamanın yeniden açılmasını ister.
3. **Kurallarım** bölümünde uygulama veya dosya bağlamını, eylemi ve isteğe bağlı olarak şarkıyı veya müzik bağlantısını seçin. **Kuralı uygula** doğrudan kaydeder ve çalışan motora iletir. Kural anahtarları ve silme işlemi de doğrudan kaydedilir. Genel ayarlar ve içe aktarma için **Değişiklikleri kaydet** kullanılır.
4. **Genel bakış** ekranındaki otomasyonu açın. Varsayılan olarak kapalıdır.

Boş liste alanı mevcut müziği devam ettirir. PDF, VS Code, Terminal, Xcode ve Windows Terminal kuralları hazır gelir; kendi listelerinizi eşleştirin. Kural uygulama alanında yerel uygulama adı veya tam uygulama kimliği kullanabilirsiniz.

Otomasyon açıkken **Ayarlar → Otomasyon davranışı → Başka medya çalarken duraklat** seçeneği algılanan arama sesinde de çalışır. Kesinti korumasını kullanmaya devam ederken **Kurallarım** bölümünden kuralları tek tek kapatabilirsiniz. Kesinti bitince Deskody kendi duraklattığı ve hâlâ doğrulayabildiği parçayı sürdürür. Kesinti sırasında müziği açmak için **Bu sefer devam et**, kesintiden sonra da duraklatılmış bırakmak için **Sessiz kal** seçeneğini kullanın.

macOS'ta aynı bölümdeki **Ekran kilitlenince duraklat** seçeneği, ekranı kilitlediğinizde müziği durdurur ve kilidi açınca aynı parçayı sürdürür. Varsayılan olarak kapalıdır ve otomasyonun açık olmasını gerektirir. Ekran kilitliyken medya tuşu veya telefonunuzla başlattığınız müzik durdurulmaz.

macOS'taki `Code` / `com.microsoft.VSCode`, Windows'taki `Code.exe` ve Linux'taki `code`, `Visual Studio Code` koşuluyla eşleşir. **Kural durumu** alanı son çalışma uygulamasını, kimliğini, dosya/sekme bilgisini, kontrol edilen oynatıcıyı ve son kural olayını gösterir. Düzenleyicide **Son algılanan uygulamayı kullan** ile kesin uygulama kimliğini alabilirsiniz. Bu tanılama verileri yalnızca bellekte tutulur.

**Müzik bağlantısı** alanı Spotify şarkı/liste/albüm ve YouTube Music şarkı/liste/radyo/mix bağlantılarını kabul eder. **Diğer oynatıcılar** listesinden Spotify seçilirse de Spotify liste komutları uygulanır; YouTube Music veya Apple Music seçiliyken Spotify bağlantıları korunur ve mevcut müzik kontrol edilir. Otomasyon yalnızca seçili oynatıcıya komut verir; Spotify kapalıyken açık YouTube Music'e kendiliğinden geçmez.

### Kural için müzik arama

**Ayarlar** bölümünde Spotify veya YouTube Music’i müzik kaynağı olarak kaydedin. Masaüstü uygulamasında kuralı açıp **Müziği çal** seçeneğini seçin. **Müzik ara** alanına en az iki karakter yazın. Sonuçlarda şarkılar, albümler ve listeler, YouTube Music’te ayrıca YouTube videoları birlikte görünür. Tek bir türü görmek için alanın altındaki düğmeleri kullanın. Adlar hemen görünür, kapaklar ayrıca yüklenir. Kapak bulunamazsa müzik simgesi görünür. Bir sonuca tıklayın ya da ↑/↓ ve Enter ile seçin. Seçim yaptığınızda bağlantı alanı kapalı kalır ve çalan müzik değişmez. **Kuralı uygula** ile bağlantı ve etiketi kaydedilir.

Aradığınızı bulamazsanız veya bir radyo ya da mix kullanmak isterseniz aramanın altındaki **Bağlantı yapıştır** bölümünü açın. Bağlantı varsa **Bağlantıyı düzenle** seçeneğini kullanın. Bölümü kapattığınızda bağlantı korunur.

- **Spotify** araması macOS’ta açık ve oturum açılmış Spotify uygulamasını kullanır. Spotify Web API etkinse bağlı hesabı kullanır. Windows ve Linux’ta şarkı aramak için bu bağlantı gerekir.
- **YouTube Music** araması herkese açık katalogda çerez kullanmadan yapılır. Sonuçlar kişisel kitaplığınızdan farklı olabilir. Bu resmî olmayan arayüz değişebilir. Oynatma için eşleştirilmiş Deskody Bridge ve açık bir YouTube Music sekmesi veya PWA gerekir.

Yazmaya kısa bir ara verdiğinizde Deskody arama metnini seçili servise iletir. Yazdıklarınızı kaydetmez. Notch aramasından çaldığınız müzikler, temizleyebileceğiniz son çalınanlar listesinde görünür. Bağlantıyı elle değiştirirseniz etiket kaldırılır.

## Platform yetenekleri

| Yetenek                | macOS                                    | Windows                             | Linux                                    |
| ---------------------- | ---------------------------------------- | ----------------------------------- | ---------------------------------------- |
| Aktif uygulama/pencere | NSWorkspace + AX                         | Win32 + UIAutomation                | X11/EWMH, Sway, Hyprland                 |
| Tarayıcı URL'si        | Safari/Chromium JXA; eklenti alternatifi | UIAutomation; eklenti alternatifi   | Eklenti                                  |
| Spotify play/pause     | AppleScript/JXA                          | GSMTC                               | MPRIS                                    |
| Spotify liste başlatma | Spotify’ın yerel CLI aracı veya Web API | **Web API gerekir**                 | MPRIS OpenUri desteklenirse veya Web API |
| Diğer oynatıcılar      | Apple Music; eklentili YouTube Music     | Seçili GSMTC oturumu; eklentili YTM | Seçili MPRIS oturumu; eklentili YTM      |
| Ses geçişleri          | Spotify/Apple Music ses seviyesi         | Spotify WASAPI oturumu              | MPRIS Volume desteklenirse               |
| Diğer medya algılama   | macOS 14.2+ CoreAudio çıkış süreçleri    | WASAPI peak meter + GSMTC           | MPRIS oynatma durumu                     |
| Manuel medya tuşu      | CGEvent sistem medya olayı               | SendInput                           | X11 XTest; Wayland'da kısıtlı            |

Tarayıcı eklentisi tüm platformlarda diğer sekmelerin `audible` durumunu ve YouTube Music oynatıcısını okuyabilir. Genel medya tuşu **yalnızca açık kullanıcı komutuyla** gönderilir: hedefi ve oynatma durumu belirsiz olan bir toggle, otonom pause yerine kullanılmaz.

### Gerçek platform sınırları

- Genel Wayland standardı, tüm uygulamalar için aktif pencere/URL okumaya izin vermez. Sway/Hyprland adaptörleri var; GNOME/KDE Wayland'da uygulama kuralları desteklenmez. Eklentiyle odaktaki tarayıcı kuralları kullanılabilir. XWayland verisi, tüm Wayland pencerelerini temsil ediyormuş gibi kullanılmaz.
- macOS 14.2 ve üzeri sürümlerde Deskody, CoreAudio ile yerel uygulamaların ve tanıyabildiği Telefon/FaceTime süreçlerinin ses etkinliğini algılar. iPhone aramasının Mac’e ulaşması ve sesinin bir arama sürecinde görünmesi gerekir. Eşleşmiş Bridge oynayan tarayıcı sekmelerini bildirir. Bridge yoksa CoreAudio açık ama sessiz tarayıcı akışlarını da sayabilir. Kesinti algılama yalnızca etkinlik bilgisini kullanır. İsteğe bağlı canlı notch göstergesi ses seviyelerini ayrıca bellekte ölçer.
- Linux'ta MPRIS dışındaki ham sistem sesi ölçülmez. Windows WASAPI kontrolü varsayılan multimedya çıkışını tarar; farklı çıkış cihazları üzerinden çalan MPRIS/GSMTC dışı sesler kaçabilir.
- Eklentili YTM seçildiğinde yerel tarayıcı ses oturumları kendini kesmemesi için dışlanır; tarayıcı içi diğer ses için eklenti kullanılır. Aynı anda tek eşleştirilmiş tarayıcı profili desteklenir. Birden fazla YTM sekmesi varsa ilk seçilen/çalan sekme korunur.
- Ses geçişinin süresi hedef değerdir. AppleScript, D-Bus, tarayıcı ve ağ gecikmeleri bunu uzatabilir. Sistem ana sesi değiştirilmez. Desteklenmeyen oynatıcılarda doğrudan play/pause uygulanır.
- `MPRemoteCommandCenter`, başka uygulamaları yöneten genel bir denetleyici değildir; uygulamanızın uzaktan medya komutlarını alması içindir. Bu nedenle üçüncü taraf kontrolünde kullanılmaz. [Apple açıklaması](https://developer.apple.com/documentation/mediaplayer/remote-command-center-events)
- Windows yönetici izni istemez. Yükseltilmiş uygulamaların UIAutomation ağacına erişim Windows tarafından sınırlandırılabilir.
- Buradaki **odak modu**, müzik otomasyonu durumudur. İşletim sisteminin bildirim/DND ayarını değiştirmez; bu özellik platformlar arasında ortak bir API'ye sahip değildir.

## Spotify masaüstü — arka planda oynatma (0.1.11)

Mac’te Spotify şarkı, liste ve albüm bağlantıları artık kurallarda kullanılabilir. Paylaşım bağlantısındaki `?si=...` kısmını silmeniz gerekmez. Spotify masaüstü uygulaması açık ve hesabınıza giriş yapılmış olmalı; bu yerel yol için Premium, Developer Client ID veya tarayıcı eklentisi gerekmez.

İçerik başlatmak için açık Spotify uygulamasının kendi paketindeki `spotify_cli` kullanılır. Spotify Connect’te bu Mac seçiliyse veya hiçbir cihazda müzik çalmıyorsa şarkı, liste veya albüm başlatılır. Başka cihaz aktifse burada dinlemeye devam etmek istediğinizde Spotify’dan bu Mac’i seçin. Normal ve tam ekran pencerelerde Spotify’ın aktive olmaması canlı testin kabul koşuludur.

Spotify güncel olmalı ve paketinde bu kontrol aracı bulunmalı (doğrulanan istemci: 1.2.99.317). Eski sürümlerde pencereyi öne getiren bir yedek yöntem çalıştırılmaz; Spotify’ı güncelleme hatası gösterilir. Duraklatma, devam etme ve ses ayarı mevcut AppleScript kontrolünü kullanır. Spotify’ın kendi hesap/reklam/içerik kısıtları geçerlidir. [Araştırma, uygulama ayrıntıları ve test sınırları](docs/SPOTIFY.md).

## Spotify Web API (isteğe bağlı)

macOS yerel kontrolünde gerekli değildir. Windows'ta belirli bir listeyi başlatmak için kullanın; GSMTC mevcut oturumu kontrol eder, playlist seçimi sunmaz.

1. Spotify Developer Dashboard'da uygulama oluşturun; hesabın ve Developer uygulamasının erişim koşullarını sağlayın.
2. Redirect URI'yi **tam olarak** `http://127.0.0.1:43828/callback` ekleyin.
3. Ayarlarda **Spotify Web API** seçeneğini açın, Client ID'yi girip kaydedin. Client secret kullanılmaz.
4. **Spotify hesabını bağla** düğmesine basın. Sistem tarayıcısında yetkilendirin.
5. Cihaz listesinden bu bilgisayarın Spotify cihazını seçip kaydedin. Cihazın Spotify'da görünmesi için önce bir parça çalın.

PKCE S256, rastgele OAuth state, iki dakikalık tek oturumlu loopback callback, HTTPS, refresh token yenileme ve 429 `Retry-After` beklemesi uygulanır. Token'lar macOS Keychain / Windows Credential Manager / Linux Secret Service'te saklanır; IPC'ye veya ayar JSON'una verilmez. Linux'ta GNOME Keyring/KWallet gibi açık bir Secret Service gerekir. **Bağlantıyı kaldır** yerel kimliği siler; Spotify hesabındaki uygulama yetkisini ayrıca Spotify hesabınızdan kaldırabilirsiniz.

Spotify oynatma Web API'si Premium ve ilgili uygulama erişimini gerektirir. OAuth gerçek hesapla bağlanmadan ağ/hesap uçtan uca testi yapılamaz. [PKCE akışı](https://developer.spotify.com/documentation/web-api/tutorials/code-pkce-flow), [oynatma API'si](https://developer.spotify.com/documentation/web-api/reference/start-a-users-playback), [redirect kuralları](https://developer.spotify.com/documentation/web-api/concepts/redirect_uri).

## Tarayıcı eklentisi

```sh
npm run extension:build
```

- Chrome/Edge/Brave: `chrome://extensions` → Geliştirici modu → Paketlenmemiş öğe yükle → `dist-extensions/chromium`.
- Firefox: `about:debugging#/runtime/this-firefox` → Geçici eklenti yükle → `dist-extensions/firefox/manifest.json`. Kalıcı dağıtım için Mozilla imzası gerekir.
- Masaüstünde **Tarayıcı köprüsü** ayarını açıp kaydedin. **Eşleştirme anahtarını göster** ile anahtarı eklenti seçeneklerine kopyalayın.
- YouTube Music için `music.youtube.com` sayfasını yenileyin, ilk parçayı elle başlatın ve uygulamada **Diğer oynatıcılar → YouTube Music · tarayıcı eklentisi** seçin. Bu oynatıcı mevcut müziği yönetir ve **Müzik bağlantısı** alanına girilen YouTube Music içeriğini açar.

Eklenti `tabs`, `storage`, `alarms` ve yerel sunucu erişimi kullanır. HTTP(S) sayfalarındaki küçük heartbeat script'i sayfa içeriğini okumadan MV3 bağlantısını canlı tutar. `music.js` yalnızca music.youtube.com üzerinde medya elementine erişir. Algılanan bağlamdan gizli sekmeler, URL sorguları, fragment'ler ve tarayıcı geçmişi gönderilmez. Kullanıcının kurala yazdığı oynatma bağlantısı ayrı bir komut olarak, yalnızca gerekli oynatma parametreleriyle (`v`, `list`, `start_radio`, `index`, `params`) eklentiye iletilir. Sistem sesi kaydedilmez.

Köprü yalnızca `127.0.0.1:43827` dinler. İstekler 256 KiB ile sınırlıdır; Host, Origin ve sabit zamanda Bearer anahtarı kontrol edilir. Bridge 0.1.15’ten itibaren eklenti, anahtarı ve sekme bilgisini ancak uygulama anahtarı bildiğini kanıtladıktan sonra gönderir; bu yüzden eklentiden önce uygulamayı güncelleyin. Anahtar sızmış olabilirse **Eşleştirme anahtarını göster → Yeni anahtar oluştur** seçeneğini kullanıp yeni anahtarı eklentiye yapıştırın. Eski bağlam sekiz saniye sonra geçersizdir. Web sayfalarına CORS izni verilmez. Anahtar kullanıcıya özel izinlerle diskte tutulur; aynı kullanıcı yetkisine sahip zararlı süreçlere karşı işletim sistemi izolasyonunun yerini almaz.

### Uygulama seçimi ve ortak kurallar (masaüstü 0.1.5)

Kural düzenleyicisinde **Şu bağlamda → Uygulamalar** seçin. Bilgisayardaki uygulamalar alfabetik listelenir; arama alanıyla bulup birden fazla kutucuğu işaretleyin. Örneğin **Visual Studio Code + Preview** seçildiğinde aynı kural ve müzik bağlantısı ikisinde de geçerlidir. Seçili uygulamalar arasında geçiş yapmak aynı playlist'i baştan açmaz. Tek şarkılık bir kurala döndüğünüzde, arada başka müzik açtıysanız şarkı yeniden çalınır. Duraklatma kuralları ve diğer medya kesicileri önceliklerini korur.

Liste yalnızca düzenleyici açıldığında veya yenile düğmesine basıldığında okunur; uygulamaları açmaz ve ek Accessibility/Admin izni istemez. macOS `/Applications`, `/System/Applications` ve `~/Applications` içindeki bundle kimlikleri; Windows Başlat menüsü EXE kısayolları/App Paths; Linux XDG `.desktop` kayıtları kullanılır. Standart konumlar dışındaki taşınabilir programlar ve bazı Windows Store uygulamaları listelenmeyebilir. **Son kullanılanı ekle** veya **Listede olmayan bir uygulama ekle** seçenekleri korunur.

Mevcut tek uygulamalı kurallar aynen okunur. Çoklu seçimde 1–64 uygulama saklanabilir; kaldırılmış bir uygulama mevcut kuraldan otomatik silinmez. Tarayıcı eklentisi 0.1.4 bu masaüstü sürümüyle uyumludur; eklenti güncellemesi gerekmez.

### YouTube Music bağlantıları (uygulama ve eklenti 0.1.4)

Uygulama ve tarayıcı eklentisi en az 0.1.4 olmalı. Eklentiyi yüklediğiniz dizinin dosyaları güncellendikten sonra `chrome://extensions` üzerindeki **Yeniden yükle** düğmesine basın; açık YouTube Music sekmesini/PWA penceresini de yenileyin. Eşleştirme anahtarı değişmez. İngilizce Chrome arayüzünde düğme **Reload** olarak görünür; macOS dilini veya Apple Events JavaScript ayarını değiştirmek gerekmez. Eski sürüm sesi sıfırda bırakmışsa YouTube Music sesini bir kez istediğiniz seviyeye getirin; yeni sürüm bu seviyeyi korur.

**Ayarlar → Diğer oynatıcılar → YouTube Music** seçin. Kural düzenleyicisinde **Bağlantı yapıştır** veya **Bağlantıyı düzenle** bölümünü açın. Aşağıdaki örneklerden birini yapıştırıp **Kuralı uygula** düğmesine basın:

- Şarkı ve liste: `https://music.youtube.com/watch?v=LkoXilp7FPY&list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg`
- Yalnızca şarkı: `https://music.youtube.com/watch?v=LkoXilp7FPY`
- Liste: `https://music.youtube.com/playlist?list=PLDRwTTP8arJ9NSwCujKB7dYA_2fVCNnDg`
- Radyo/mix: YouTube Music'te açılan radyo veya mix'in `watch?v=…&list=…` bağlantısını kullanın; varsa `start_radio=1` korunur.

Mevcut YouTube Music sekmesinde sayfa içi (`yt-navigate`) yönlendirme kullanılır. Otomatik geçişlerde sayfa yeniden yüklenmez, pencere/sekme öne getirilmez ve `beforeunload` / “Leave app?” koruması tetiklenmez veya devre dışı bırakılmaz. Sayfa içi yönlendirme hazır değilse hata gösterilir; tam sayfa açmaya geri dönülmez. Liste sayfasında istenen listedeki ilk şarkının bağlantısı açılır; oynatma başlamadan başarı onayı verilmez. Aynı hedef her taramada yeniden açılmaz. Ses geçişi eklentide tek işlem olarak yapılır; Rust ayrıca sesi sıfırlamaz ve sekme sessize alınmaz. Oynatıcı kimliği ve ilerleyen oynatma süresi kontrol edilir; adres çubuğundaki liste parametresinin birebir eşit olması gerekmez. Doğrulama zaman aşımında çalan parça duraklatılmaz ve önceki ses/mute ayarı geri yüklenir. Kullanıcının açık iptal/durdurma komutu ise çalmayı durdurur. Hedef, eşleştirilen hesabın erişebildiği bir içerik olmalı. Otomatik oynatma engellenirse hata görünür; sayfada bir kez Çal'a basıp tekrar deneyin. Kişisel mix/radyo sırasını YouTube Music belirler; uygulama kendi kuyruğunu üretmez.

Bağlantı açma işlemi en fazla 16 saniye onay bekler. Kullanıcının yeni kaydetme/duraklatma/kapatma komutu beklemeyi iptal eder; bekleyen eklenti işlemi de iptal edilir. Yeni bağlam taraması mevcut geçiş tamamlandıktan sonra yapılır. YouTube Music'in sayfa yapısı değişirse liste sayfasından ilk şarkıyı bulma uyarlama gerektirebilir; doğrudan `watch` bağlantıları bu adıma ihtiyaç duymaz.

Deskody Bridge 0.1.8, manuel oynatma/duraklatma, parça değiştirme ve sarma komutlarını
bekleyen yerel bağlantı üzerinden ileterek heartbeat beklemesini azaltır. Bu iyileştirme
uygulama ve eklentinin birlikte güncellenmesini gerektirir. YouTube Music’in kendi
yükleme süresi devam edebilir. Eklentiyi yeniden yükleyip YouTube Music sekmesini/PWA’yı
yenileyin; eşleştirme korunur.

Bridge 0.1.9, süre ve sarma işlemlerini aynı YouTube Music parçasının zaman çizelgesine
bağlar; parça değişirken karışan süre/konum örneklerini kullanmaz. Toplam süre
YouTube Music’in kendi çubuğundan doğrulanır; sarma sınırı gerçek, hassas süreyi korur. Düzeltme için
eklentiyi yeniden yükleyip YouTube Music’i yenileyin; eşleştirme korunur.

Bridge 0.1.12, güncelleme sonrası listeye kaydetmeyi düzeltir: Chrome, yeniden başlatılsa bile
önceki arka plan betiğini çalıştırıp oynatma listelerini iletmeyebiliyordu.

## Deskody Notch (macOS)

Fareyi Mac’in çentiğinin üzerinde ekranın en üst kenarına götürün: siyah yüzey
yumuşakça açılıp kapak, parça/sanatçı,
seek, önceki/oynat-duraklat/sonraki, aktif kural ve akış kontrolünü gösterir. Fareyi
uzaklaştırınca küçülür; kısa kapanma gecikmesinde geri dönerseniz açık kalır.
Küçült düğmesine bastıktan sonra yeniden açmak için fareyi uzaklaştırıp geri getirin.
Kontrolleri kullanmak mevcut uygulamanızı veya Space’inizi değiştirmez.

Kurallarınızı açmak için sol üstteki **dalga** düğmesine tıklayın; akış kontrolü açıkken içi dolu
görünür. Akış kontrolünü veya bir kuralı açıp kapatmak için satırına tıklamanız yeterli. Oradaki
**Deskody’yi aç**, kural ekleyip düzenlediğiniz ana pencereyi açar. Notch’taki her sayfa, açıldığı
düğmeyle kapanır.

Büyüteç düğmesine basarak kayıtlı müzik kaynağınızda (Spotify veya YouTube Music) arama
yapabilirsiniz. En az iki karakter yazınca şarkılar, videolar, albümler ve listeler birlikte
görünür. Alanın altından tek bir tür de seçebilirsiniz. Spotify’da video yoktur. Sonuca
tıklayınca ya da ok tuşlarıyla seçip Enter’a basınca müzik hemen başlar. Tab sonraki türe
geçer. Esc önce metni temizler, sonra kontrollere döner. Arama
kapanınca klavye kullandığınız uygulamaya geri döner. Seçtiğiniz müzik mevcut kural
geçerli olduğu sürece çalar. Başka bir çalma kuralı kendi müziğini başlatır, duraklatma
kuralları da geçerliliğini korur. Kural editöründeki müzik aramasının koşulları burada da
geçerlidir.

Arama, siz yazmaya başlamadan önce buradan **son çaldıklarınızı** ve **favorilerinizi**
listeler. Bir sonucu favorilere eklemek veya çıkarmak için yıldızına basın. **Temizle** son
çalınanları siler. İki liste de yalnızca bilgisayarınızda durur.

Oynatıcınız destekliyorsa şu düğmeler de görünür:

- **Sıraya ekle** (sonuç satırında veya Shift+Enter) müziği, çalanı kesmeden sonrasına ekler.
  Spotify’da yalnızca tek şarkılar eklenebilir. YouTube Music’te albüm ve listeler de
  eklenir; sıraya aldığınız şarkıların sonuna yerleşir.
- **Sıradakiler** (sol altta) çentiği aşağı uzatıp sonra çalacak şarkıları gösterir. Kapatmak için
  yeniden basın. Spotify uygulamasında ve YouTube Music’te çalışır. Çalmak için şarkıya tıklayın,
  yerini değiştirmek için sürükleyin. Üzerindeki düğmeler şarkıyı hemen sonraya alır veya sıradan
  çıkarır; sağ tık da aynılarını sunar. Spotify uygulamasında bu yolla atladığınız şarkılar sırada kalır.
- **Önerilen şarkılar** şarkı adının yanındaki kapaklardır: YouTube Music’te ana sayfanızın ilk
  şarkıları, Spotify uygulamasında Daily Mix listelerinizden şarkılar. Adını görmek için üzerine
  gelin, çalmak için tıklayın, devamı için yana kaydırın. Sağ tıkla sıraya da eklenir.
  Üstlerindeki küçük ok sonraki şarkıları getirir.
- **Sözler** (sağ altta) YouTube Music’te çalan şarkının sözlerini, varsa gösterir.
- **Kalp** çalan şarkıyı beğenir veya beğeniyi geri alır. Spotify uygulamasında ve oturum
  açılmış YouTube Music’te çalışır.
- **Artı** (kalbin yanında) çalan şarkıyı kendi listelerinizden birine kaydeder. Listeyi seçin
  veya adını yazarak süzün. Bu sırada sonraki şarkı başlasa bile düğmeye bastığınız şarkı
  kaydedilir. Spotify uygulamasında ve oturum açılmış YouTube Music’te çalışır.
- **10 saniye** düğmeleri (oynat düğmesinin iki yanında) şarkıyı geri veya ileri sarar. Daha
  fazla sarmak için art arda basın.
- **Tekrar** ve **karıştırma** (sağda) açıkken parlak görünür. YouTube Music’te tekrar sırayla
  kapalı, liste ve tek şarkı arasında geçer. Spotify uygulaması tek şarkıyı tekrarladığını
  bildirmediği için orada düğme yalnızca liste tekrarını açıp kapatır. YouTube Music’te
  karıştırma, sayfanın kendi düğmesi gibi çalışır ve başka bir şarkıya geçebilir.
- **Raptiye** (alt satırda) çalan müziği, kullandığınız uygulamada hep çalınacak müzik yapar. Deskody o
  uygulamanın çalma kuralını günceller, yoksa yeni kural oluşturur. Birkaç saniye boyunca
  **Geri al** görünür. Bir duraklatma kuralı veya daha özel bir kural geçerliyse hiçbir şey
  değişmez ve Deskody o kuralın adını gösterir. Raptiye yalnızca
  akış kontrolü açıkken görünür.

Sol üstteki **kitaplık** düğmesi Spotify veya YouTube Music’te kaydettiğiniz listeleri ve
albümleri gösterir; kendi listeleriniz de buradadır. Çalmak için birine tıklayın. Ada veya sahibine
göre süzmek için yazın, yalnızca listeleri veya albümleri görmek için Tab’a basın. YouTube Music’te
son etkinlik üstte durur ve beğendiğiniz müzikler de listelenir. Bu Mac’teki Spotify uygulamasıyla
ve oturum açtığınız YouTube Music’le çalışır. Sanatçılar, podcast’ler ve Spotify’ın Beğenilen
Şarkılar listesi gösterilmez.

YouTube Music’te sıra ve kalp için Deskody Bridge 0.1.10, listeye kaydetmek için 0.1.11, kitaplık
için 0.1.13, tekrar ve karıştırma için 0.1.14, sıradakiler ve sözler için 0.1.16 gerekir.
Sıradakileri değiştirmek için 0.1.17 gerekir; 0.1.16’da yalnızca liste görünür. Önerilen şarkılar için 0.1.21 gerekir. Spotify Web API ile sıra, tekrar ve
karıştırma çalışır ama beğenemez, listeye kaydedemez ve kitaplığı açamazsınız. Diğer oynatıcılar bunların hiçbirini desteklemez.

Kapalıyken kameranın yanında küçük kapak ve yedi ince ses çubuğu görünür.
Parça değiştiğinde hem açık hem kapalı notch, yeni kapak yüklenirken önceki kapağı
kısa süre gösterir. Yeni kapak yumuşakça görünür ve kapalı notch’taki çubuklar da
kapağın rengine geçer. Kapak gelmezse gösterge müzik notasına ve nötr çubuklara geçer.
**Ayarlar → Deskody Notch → Kapalı notch’ta çalan müziği göster** ile
bunları gizleyebilirsiniz; fareyle açılan kontroller çalışmaya devam eder. Bu
tercihler hemen kaydedilir ve yeniden açılışta hatırlanır. Açık panel daha kompakt
bir yerleşim, yumuşak açılma ve kademeli kapanma geçişi kullanır. Çentiksiz
ekranlarda üst ortada sanal çentik kullanılır. Varsa çentikli ekran seçilir; ekran
bağlantısı değişince konum yeniden hesaplanır. Hareketi Azalt ayarına uyar;
uyku/oturum askıya alınırken fare takibi durur.

macOS 14.2 ve üzeri sürümlerde **Ayarlar → Deskody Notch → Çubukları müzikle eşleştir**
seçeneğini açın. Yedi ince çubuk, daha hafif sesler de dahil olmak üzere baslardan
tizlere kadar müziğe tepki verir.
Spotify masaüstü uygulamasında veya Apple Music’te müzik başlatın ve macOS istediğinde
sistem sesi izni verin. YouTube Music kullanıyorsanız **YouTube Music tarayıcısı**
alanından Deskody Bridge ile eşleştirdiğiniz tarayıcıyı da seçin. Aynı tarayıcının
diğer sekmelerinden gelen ses çubukları etkileyebilir.

Bu özellik varsayılan olarak kapalıdır. Deskody sesi cihazda işler, mikrofonu
kullanmaz, sesi kaydetmez veya başka bir yere göndermez. İzin yoksa veya ses
alınamıyorsa çubuklar hareketsiz kalır. Spotify Web API cihazları desteklenmez.
Seçeneği kapatarak normal çubuk animasyonuna dönebilirsiniz.

Notch varsayılan olarak tam ekran uygulamaların üzerinde de görünür ve desteklenen macOS
sürümlerinde kaydırma animasyonu boyunca ekranda sabit kalır. Space değiştirirken açık ya da
kapalı durumunu korur. Yalnızca masaüstünde görünmesi için **Ayarlar → Deskody Notch → Tam ekran
uygulamalarda göster** seçeneğini kapatın. Güncelleme, Mac’inizde kayıtlı tercihi değiştirmez. Bu tercih müziği kesmeden
hemen kaydedilir. Sarma sırasında süre canlı önizlenir ve oynatıcı onaylayana kadar
seçilen konum korunur.

**Ayarlar → Deskody Notch** veya menü çubuğundaki **Notch’u göster** ile açıp
kapatabilirsiniz. Tercih hemen kaydedilir ve sonraki açılışlarda hatırlanır. Spotify
ve YouTube Music mevcut seçili oynatıcı entegrasyonunu kullanır; bu notch sürümü için
ek eklenti güncellemesi gerekmez. [Uygulama ve test sınırları](docs/NOTCH.md).
Windows/Linux mevcut hızlı paneli kullanmaya devam eder.

## Çalan müzik kontrolleri

Ana pencere ve hızlı kontrollerde albüm kapağı, parça/sanatçı, geçen/toplam süre, seek çubuğu ve önceki/oynat-duraklat/sonraki düğmeleri bulunur. Komutlar seçili oynatıcıya gider; penceresini öne getirmez. Duraklatılmış parçada seek yapmak müziği başlatmaz; parça atlamak kuralın listesini yeniden açmaz. Oynatıcının desteklemediğini bildirdiği kontroller (reklam/canlı yayın/hesap kısıtları dahil) pasif kalır. Kapak yüklenemezse müzik simgesi gösterilir.

- **macOS Spotify:** açık masaüstü uygulamasının JXA arayüzü kullanılır. Bu yerel kontroller için Premium, eklenti veya Developer Client ID gerekmez; Spotify'ın kendi oynatma kısıtları geçerlidir.
- **Windows Spotify:** kapak, süre ve desteklenen kontroller GSMTC üzerinden alınır. Bu kontroller için eklenti veya Web API gerekmez. Kuraldan belirli bir içerik bağlantısını başlatma özelliği ise halen Web API gerektirir.
- **macOS/Windows YouTube Music:** **Deskody Bridge 0.1.7+** yükleyin, eklentiyi yeniden yükleyip açık YTM sekmesini/PWA'yı yenileyin. Mevcut eşleştirme korunur. Eski eklentide oynat/duraklat çalışır; yeni kontroller gelmez.

Medya kontrolleri görünürken konum daha sık güncellenir; gizli pencereler bu hızlı taramayı sürdürmez. [Medya entegrasyonunun ayrıntıları ve sınırları](docs/MEDIA-CONTROLS.md).

## Paketleme

Paketleri hedef işletim sisteminde üretin:

```sh
# macOS: .app ve .dmg
npm run bundle -- --bundles app,dmg

# Windows: NSIS .exe
npm run bundle -- --bundles nsis

# Linux: .deb ve .AppImage
npm run bundle -- --bundles deb,appimage
```

Çıktılar `src-tauri/target/release/bundle/` altındadır. macOS'ta otomatik test/CI için `CI=true` DMG'nin Finder yerleşim betiğini atlar. Linux AppImage için `APPIMAGE_EXTRACT_AND_RUN=1` kullanılabilir. `.github/workflows/build.yml` üç yerel runner üzerinde test, lint ve paket üretir; paketleri artifact olarak saklar, yayınlama yapmaz.

macOS Intel/universal dağıtım için ilgili Rust target'larını kurup `npm run bundle -- --target universal-apple-darwin --bundles app,dmg` kullanın. Yerel geliştirme paketi ad-hoc imzalanır; Apple Developer imzası ve notarization içermez. Dağıtım imzası için `bundle.macOS.signingIdentity` değerini kendi Developer ID kimliğinizle değiştirin. Dağıtımda Apple sertifikası/notarization ve Windows code signing bilgilerini kendi CI secrets alanınıza ekleyin; anahtarlar repoya konmaz. [Tauri macOS signing](https://v2.tauri.app/distribute/sign/macos/), [Windows signing](https://v2.tauri.app/distribute/sign/windows/).

## Mimari

```text
src/                         React arayüzü ve tipli IPC istemcisi
  App.tsx                    Kontrol paneli, kurallar, ayarlar, etkinlik
  bridge.ts                  invoke + listen; ayrı web önizlemesi
  settings.ts                İçe aktarma ve form doğrulama
src-tauri/src/
  model.rs                   IPC/veri sözleşmeleri
  platform/mod.rs            Platform trait + cfg seçimi
  platform/macos.rs          JXA oynatıcı ve tarayıcı adaptörü
  platform/windows.rs        Win32, UIAutomation, GSMTC, WASAPI
  platform/linux.rs          X11, compositor, MPRIS
  engine.rs                  Saf öncelik motoru ve monotonic debounce
  media.rs                   Oynatma sahipliği, manuel müdahale, fade
  runtime.rs                 Seri iş kuyruğu, snapshot, iptal, hata beklemesi
  config.rs                  Doğrulama, atomik kayıt, Spotify URI güvenliği
  browser.rs                 Eşleştirilmiş loopback köprüsü ve YTM adaptörü
  spotify.rs                 OAuth/PKCE, güvenli depo, Spotify Web API
  spotify_desktop.rs         macOS Spotify yerel CLI oynatma ve cihaz seçimi
  desktop.rs                 Tauri komutları, tray ve pencere yaşam döngüsü
src-tauri/native/macos.m      Rust FFI için küçük Cocoa/AX/CoreAudio katmanı
browser-extension/           Chromium eklentisi kaynakları
scripts/package-extension.mjs Chromium ve Firefox manifest üretimi
tests/                       Playwright kullanıcı akışları + gerçek eklenti testi
docs/ARCHITECTURE.md          Kararlar, IPC ve operasyonel sınırlar
```

## Doğrulama

```sh
npm run check
npm run test:rust
npx playwright install chromium
npm run test:e2e
cargo fmt --manifest-path src-tauri/Cargo.toml --check
cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets -- -D warnings
```

Rust testleri kural önceliği, sahte alan adları, PDF tespiti, debounce, fade hatasında sesi geri yükleme, kullanıcı pause davranışı, aynı playlist'e kesinti sonrası dönüş, PKCE ve köprü doğrulamasını kapsar. Playwright testleri kural oluşturma/kaydetme/silme, modal klavye davranışı, mobil taşma, tarayıcı hata kontrolü ve gerçek Chromium eklentisinin temizlenmiş URL + kimlik anahtarı göndermesini sınar.

Gerçek Spotify/Apple Music hesapları, macOS TCC izinleri ve fiziksel Windows/Linux masaüstü oturumları kullanıcı ortamında kabul testi gerektirir. Çapraz `cargo check`, bir hedefin çalışma zamanı veya kurulum paketini doğrulamaz.

## Gizlilik ve kurtarma

Varsayılan yol işletim sisteminin uygulama ayar dizinidir (`dev.musicoptimizer.desktop`). `DESKODY_CONFIG_DIR` ortam değişkeniyle ayrı bir ayar dizini seçilebilir; testlerde kullanıcı ayarlarını etkilemeden çalıştırmak içindir. OAuth token'ları bu override'dan bağımsız olarak sistem güvenli deposundadır.

Ayarlar geçici dosya + fsync + atomik değiştirme ile kaydedilir. Bozuk veya bilinmeyen sürümlü ayarlar otomatik olarak silinmez; otomasyon kapalı başlar ve hata görünür. Kullanıcı kaydettiğinde dosya yenilenir. En fazla 100 kural kabul edilir. Notch aramasından çalınan müzikler ve favoriler, ayarların yanındaki `music-library.json` dosyasında saklanır: başlık, sanatçı, tür ve bağlantı; kapak saklanmaz. Bu dosya hiçbir yere gönderilmez. Son 40 etkinlik yalnızca bellektedir; aktif pencere başlığı ve temizlenmiş URL diske yazılmaz. Şarkı arama sonuçları, medya kontrolleri veya kompakt notch görünürken Deskody, izin verilen Spotify/YouTube kapak CDN’lerinden görsel isteyebilir. İndirmeler boyut ve süreyle sınırlıdır, yönlendirme izlemez ve yalnızca bellekte önbelleğe alınır. Görsel sağlayıcı normal ağ metadatasını görebilir; kurallar ve aktif uygulama/tarayıcı bağlamı bu isteklere eklenmez. İsteğe bağlı Spotify Web API ayrıca kimliği doğrulanmış istekler yapar.


### macOS sistem menüsü (0.1.9)

Deskody’nin macOS hızlı kontrolleri artık doğrudan `NSStatusItem` → `NSMenu` içinde sunulur. Menü arka planını, cam/saydamlık görünümünü, açık/koyu temayı, gölgeyi, simgenin seçili halini ve tam ekranda menü çubuğu davranışını macOS çizer ve yönetir. Yeşil uygulama teması bu menüde kullanılmaz. macOS 26 kendi güncel menü görünümünü, eski sürümler kendi yerel menü stilini kullanır.

Akış ve kural anahtarları gerçek `NSSwitch`; simgeler SF Symbols, metinler sistem yazı tipi ve semantik sistem renkleridir. Kontroller menüyü kapatmadan çalışır. Oynat/duraklat, gerektiğinde otomasyona dönüş, hata gösterimi, ana uygulamayı açma, yenileme ve çıkış korunur. Kurallar uzunsa yerel kaydırma alanında listelenir. Menü açıkken başka uygulamaya/masaüstüne geçiş yaptırılmaz; ana pencere yalnızca açıkça seçildiğinde açılır. macOS’ta hızlı kontroller için webview oluşturulmaz; Windows/Linux React paneli devam eder.

Yerel entegrasyon testi: `python3 scripts/test-native-menu.py`. Test kendi normal ve tam ekran pencerelerini kullanır, kullanıcı ayarlarına veya müziğine dokunmaz. [Apple’ın menü içinde özel görünümler belgesi](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/MenuList/Articles/ViewsInMenuItems.html) ve SDK `NSMenuItem.view` davranışı temel alınmıştır. 0.1.8’deki NSPanel barındırıcısı macOS üretim yolunda artık kullanılmaz.

### macOS tam ekran ve Spaces desteği (0.1.8, önceki uygulama)

Hızlı panel artık macOS’ta gerçek bir AppKit `NSPanel` içinde açılır. VS Code gibi başka bir uygulama tam ekrandayken veya farklı bir masaüstündeyken menü çubuğundaki Deskody simgesine tıklayabilirsiniz; panel o ekranda açılır ve Deskody’nin ana penceresine/masaüstüne geçiş yaptırmaz. Ana pencere yalnızca **Deskody’yi aç** ile getirilir. Menü çubuğu tam ekranda gizliyse imleci ekranın üstüne götürün.

Panel başka bir uygulamayı etkinleştirmeyen `nonactivatingPanel`, tüm Spaces için `canJoinAllSpaces`, tam ekran için `fullScreenAuxiliary` davranışlarını kullanır. macOS 13 ve üzerinde Stage Manager için `canJoinAllApplications` de uygulanır. macOS 12 desteği korunur. Panel dışına tıklama, Escape, uygulama/Space/ekran değişimi paneli kapatır. Panel kullanımı için yeni bir Erişilebilirlik veya Input Monitoring izni istenmez; otomasyonun mevcut uygulama algılama izinleri ayrı kalır.

Yerel test: `python3 scripts/test-native-panel.py`. Bu komut üretimdeki panel kodunu gerçek WebKit ile çalıştırır; ayrıca otomatik kapanan ayrı bir tam ekran test uygulaması açar. Testler, tam ekran uygulamasının aktif Space’inde kalındığını, panelin uygulama aktivasyonunu değiştirmediğini, WebKit bağlantısını ve klavye davranışını doğrular.

Dayanak: Apple’ın [nonactivatingPanel](https://developer.apple.com/documentation/appkit/nswindow/stylemask-swift.struct/nonactivatingpanel), [fullScreenAuxiliary](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/fullscreenauxiliary), [canJoinAllApplications](https://developer.apple.com/documentation/appkit/nswindow/collectionbehavior-swift.struct/canjoinallapplications) ve [olay izleme](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/MonitoringEvents/MonitoringEvents.html) belgeleri.

### Menü çubuğundan hızlı kontrol (0.1.7)

macOS ve Windows’ta Deskody simgesine sol tıklamak ana pencere yerine küçük bir kontrol paneli açar. Akış kontrolünü ve her kuralı ayrı ayrı açıp kapatabilir, seçili oynatıcıyı oynatıp duraklatabilir, elle duraklattıktan sonra **Otomasyona dön** ile kuralları yeniden devreye alabilirsiniz. Akış kontrolünü kapatmak mevcut müziği durdurmaz. Kapalıyken yapılan kural seçimleri kaydedilir ve otomasyon yeniden açıldığında uygulanır.

Deskody’de müziği duraklattığınızda, çalışma bağlamının oturmasını bekleyen çalma kuralı da bekler. Kısa uygulama geçişleri ve medya kesintileri duraklatma tercihinizi korur. Kontrolü hemen geri vermek için **Otomasyona dön** seçeneğini kullanabilir veya başka bir çalışma bağlamına geçip orada kalabilirsiniz.

Panel son uygulamayı, eşleşen kuralı ve parça bilgisini gösterir. **Deskody’yi aç** ana pencereye geçer; Escape, kapatma düğmesi veya panel dışına tıklamak paneli gizler. Sağ tıklama menüsü de hızlı kontrole, ana pencereye ve çıkışa erişim sağlar. Linux’ta tray tıklama olayları desteklenmediği için panel tray menüsündeki **Hızlı kontrol** üzerinden açılır; konum bilgisi yoksa birincil ekranın sağ üstüne yerleşir. Bu platform sınırı [Tauri tray belgelerinde](https://v2.tauri.app/learn/system-tray/) açıklanır.

İlk kurulumda ana pencere açılır; kaydedilmiş ayarları olan sonraki başlangıçlar menü çubuğunda çalışır. Uygulamayı Finder’dan yeniden açmak ana pencereyi getirir. Panelde kural değişiklikleri doğrudan kaydedilir ve ana pencereyle eşzamanlanır. Ana penceredeki kaydedilmemiş diğer alanlar korunur. Panel açılınca Deskody’nin kendisi müzik bağlamı sayılmaz; son dış uygulama korunur. İlgisiz bir kuralın anahtarını değiştirmek çalan listeyi yeniden başlatmaz. Eklentiyi yeniden kurmak veya eşleştirmek gerekmez.

### Deskody adı ve sürüm bilgisi (0.1.6)

Uygulama adı Deskody, tarayıcı eklentisi Deskody Bridge’dir. macOS paketi `Deskody.app`, çalıştırılabilir dosya `deskody` adını taşır. Arayüzün altındaki sürüm bilgisi doğrudan `package.json` sürümünden derlenir. Tarayıcı eklentisindeki yeni adı görmek için mevcut eklentiyi **Reload / Yeniden yükle** ile güncelleyin; eşleştirme anahtarı korunur.

Önceki kurulumlarla uyum için OS bundle kimliği (`dev.musicoptimizer.desktop`), ayar dizini, Spotify keyring hizmeti, Firefox extension kimliği ve sayfa köprüsünün dahili olay adları korunur. Böylece isim değişikliği yeni bir hesap/eşleştirme gerektirmez. `MUSIC_OPTIMIZER_CONFIG_DIR` eski ortam değişkeni de desteklenir; `DESKODY_CONFIG_DIR` önceliklidir. Web önizlemesi eski yerel ayar anahtarını okuyabilir; yeni kayıtlar `deskody-preview-v1` anahtarına yazılır.
