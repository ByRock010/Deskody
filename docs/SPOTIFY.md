# Spotify masaüstü — arka planda oynatma (0.1.11)

## Sorun ve araştırma

Spotify’ın `Spotify.sdef` sözlüğündeki AppleScript `play track` komutu `spfy/PCtx` olayına karşılık gelir. JXA, doğrudan Apple Event (`WaitForReply | NeverInteract`), `in context` ve `NSWorkspaceOpenConfiguration.activates = NO` ile URL açma denemelerinde bu istemci kendisini yine aktive etti. [Spotify Community’de aynı davranışın kullanıcı bildirimi](https://community.spotify.com/t5/Desktop-Mac/Bug-report-AppleScript-amp-quot-play-track-amp-quot-command/m-p/6938676) bulunuyor; bütün sürümler için resmi garanti değildir. [Apple AESendMode belgesi](https://developer.apple.com/documentation/coreservices/aesendmode) gönderici bayraklarını tanımlar; bunlar alıcı uygulamanın kendi aktivasyon çağrılarını yasaklamaz.

0.1.10, Spotify aktive olduktan sonra eski uygulamayı geri aktive ediyordu. Bu, kullanıcının beklediği arka plan davranışını sağlamadı. 0.1.11 bu yolu ve odak gözlemcisini tamamen kaldırır.

## Yeni yol: Spotify’ın paketlediği yerel kontrol aracı

Kurulu Spotify 1.2.99.317 paketinin `Contents/MacOS/spotify_cli` dosyası incelendi. Birincil kaynak doğrudan bu çalıştırılabilir dosyanın `--help`, `play --help`, `devices transfer --help`, `status --format json` ve `version` çıktılarıdır. Aynı adlı üçüncü taraf Python/Rust araçları kullanılmaz, bir araç indirilmez ve Spotify paketine müdahale edilmez.

- `native/spotify.m`, `com.spotify.client` kimliğiyle **çalışan** uygulamanın bundle URL’sinden CLI yolunu bulur. `/Applications` sabit varsayımı veya `$PATH` araması yoktur. Spotify kapalıysa uygulamayı başlatmaz.
- `spotify_desktop.rs`, doğrulanmış canonical Spotify URI’siyle çalışır. Komutlar shell olmadan argv üzerinden yürütülür; her biri dört saniye ve sınırlı stdout/stderr bütçesine sahiptir. Zaman aşımında alt süreç sonlandırılır ve beklenir.
- `devices list --format json` içindeki `is_self` bu Mac’in Spotify örneğini belirler. `is_local` tek başına yeterli değildir: ağdaki başka bir cihazı seçmemeliyiz. Eksik, belirsiz veya geçersiz yerel kimlikte oynatma yapılmaz.
- Cihaz listesinde yerel Spotify oturumu etkinse `play URI` gönderilir. Hiçbir cihaz etkin değilse de komut gönderilir: Spotify 1.3.11 bu durumda `active_device_id` alanını boş metin olarak döndürür, eksik veya `null` değer de aynı sayılır. Başka oturum etkinse kullanıcı Spotify’dan bu Mac’i seçebilir. Spotify CLI 1.2.99’da `play URI --device ID` aktarım yapabilir. Deskody bu bayrağı yalnızca hiçbir cihaz etkin değilken ve listede başka cihazlar da varken, bu Mac’i belirtmek için kullanır; etkin bir cihazdan oynatmayı almaz. Liste sorgusu ve çalma isteği arasındaki eşzamanlı cihaz değişikliklerini Spotify yönetir.
- Başarılı `play URI --format json` çıktısı bu sürümde boş, exit code 0’dır. Komut hataları ve beklenmeyen yanıtlar sessiz başarı sayılmaz. Hata durumunda PCtx, URL açma, tarayıcı veya uygulama aktivasyonu **fallback’i yoktur**.
- Duraklatma/devam etme ve uygulama ses seviyesi mevcut JXA komutlarıyla çalışır; bunlar yeni içerik başlatan `play track` değildir. Ses geçişi ve YouTube Music akışı korunur.

Premium, Spotify Developer uygulaması, Client ID, Deskody için OAuth veya tarayıcı eklentisi gerekmez. Açık Spotify masaüstü uygulamasındaki oturum kullanılır. CLI’nin bulunmadığı eski/alternatif Spotify dağıtımlarında kullanıcıya güncelleme gerektiği söylenir. Bu, Spotify’ın kararlı ve sürümler arası garanti edilmiş bir üçüncü taraf SDK sözleşmesi değildir; paket içeriği veya çıktı şeması değişirse adaptörün güncellenmesi gerekebilir. Hesabın reklam, bölge ve içerik kısıtları geçerlidir.

Bu değişiklik macOS adaptöründedir. Windows GSMTC ve Linux MPRIS yolları değiştirilmez; Windows’ta URI başlatmanın mevcut Web API gereksinimi bu Mac düzeltmesiyle kalkmış değildir.

## Müzik araması

Yerel macOS araması, çalışan istemcinin aynı paket yolundan `spotify_cli search <sorgu> --type <türler> --limit 12 --format json` çağırır. Bu komut için aktif Connect cihazı aranmaz. 1.2.99.317 sürümündeki `tracks[]` kayıtlarında `uri`, `name` ve metinlerden oluşan `artists` dizisi bulunur. Spotify Web API açıkken [Search for Item](https://developer.spotify.com/documentation/web-api/reference/search) aynı OAuth bağlantısıyla çağrılır. Bu yoldaki `tracks.items[]` sanatçı nesneleri içerir. Her iki yanıttan da yalnızca doğrulanmış kimliklerle bağlantı oluşturulur.

Yerel aramadaki `spotify:image:` kimliğinin 40 onaltılık karakteri doğrulanıp Spotify görsel adresi oluşturulur. Web API sonuçlarında `album.images` içinden küçük bir kapak seçilir. Deskody, kapakları izin verilen sunuculardan arka planda indirir. Kural dosyasına görsel veya kapak adresi eklenmez.

Varsayılan arama üç türü birlikte ister: `track,album,playlist`. Bu biçim Web API’de de geçerlidir. CLI’da `--limit` toplam sonucu, Web API’de her türün sonucunu sınırlar. Yanıt türlere göre gruplanır, gruplar arasında tek bir sıralama yoktur. CLI’ın `categories_order` alanı en iyi eşleşen grupları önce sayar; Deskody grupları bu sırayla gösterir. Toplam 12’yi aşarsa en uzun grubu kısaltır. Spotify araması video türü sunmaz.

Albüm kayıtları şarkılarla aynı `uri`, `name`, `artists` ve `image` alanlarını taşır. 2026-12-27’de çalışan istemcinin `playlists[]` kayıtlarında `uri`, `name`, `author` ve `image` görüldü. Kapağı olmayan listelerde `image`, dört albüm görselini `spotify:mosaic:` ile sıralar; Deskody ilkini gösterir. Web API `playlists.items[]` içinde kullanılamayan listeler için `null` döndürebilir.

## Sıra, beğeniler ve listeler

2026-12-27’de 1.2.99.317 istemcisinde şu komutlar incelendi:

- `queue add <uri>` yalnızca şarkı kabul eder. Hiçbir şey eklemese de “Added to queue” yazar. Bu yüzden Deskody `queue list --format json` çıktısındaki `next_tracks[]` içinde şarkıyı arar; bulamazsa hata gösterir.
- `library contains <uri> --format json`, `{"contains":{"<uri>":true}}` döndürür. `library add` ve `library remove` sonrasında durum yeniden okunur.
- Sıra komutundan önce etkin cihazın bu Mac olduğu doğrulanır.
- 2026-12-31’de `history top`, `history recent` ve `taste` hesapta “HTTP request failed” verdi. Ana sayfa komutu yok. Öneriler bu yüzden aramada bulunan Daily Mix listelerinden gelir.
- `playlist get` aynı anda üç veya daha çok çalışınca bazı komutlar hiç yanıt almıyor; ikisi sorunsuz. Listeler bu yüzden en çok ikişer okunur.
- 2026-12-31’de yardım metninde `queue move <from> <to>` ve `queue remove <position>` görüldü (konumlar 0’dan başlar). Bir şarkıya doğrudan geçen komut yok: Deskody şarkıyı başa taşıyıp `next` çağırır. Her değişiklikten sonra sıra yeniden okunup karşılaştırılır. Bu komutlar gerçek bir hesapta henüz denenmedi.
- `library list --type playlist` listelerin sahibini söylemez. Bu yüzden her liste `playlist get <uri> --format json` ile okunur (aynı anda en çok sekiz komut). Yalnızca `is_owned` veya `collaborative` olanlar sunulur. Artık bulunmayan listenin adı boştur; atlanır.
- `playlist add <liste> <şarkı>` öncesinde ve sonrasında listenin `tracks[].uri` alanlarına bakılır: şarkı zaten varsa eklenmez, eklendikten sonra görünmezse hata gösterilir. `track_count`, dönen şarkı sayısından büyük olabildiği için ölçüt değildir.

Kitaplık görünümü için 2026-12-28’de aynı istemcide `library list --limit 200 --format json` okundu. Listeler, albümler ve podcast’ler tek yanıtta karışık gelir; kayıtlarda `uri`, `name`, `type` ve `artists` bulunur, kapak bulunmaz. `lookup <uri...> --format json` tek komutta birden çok kaydın `contributors[].name` ve `image_url` alanlarını verir. Deskody bunu 50’şerli gruplarla çağırır; başarısız olursa kapaksız adları gösterir. `--type` yalnızca `playlist`, `album` ve `artist` için süzer; `track` bütün listeyi döndürür. Beğenilen şarkılar bu yanıtta yer almaz. Liste kapakları `spotifycdn.com` altındaki farklı sunuculardan gelir.

Tekrar ve karıştırma 2026-12-28’de duraklatılmış oynatıcıda denendi ve eski durumuna döndürüldü. AppleScript’teki `shuffling` ve `repeating` okunup yazılabiliyor; değişiklik yaklaşık bir saniye içinde görünüyor. `repeating` yalnızca liste tekrarında `true` olur, tek şarkı tekrarında `false` kalır. `spotify_cli repeat track` modu değiştirir ama hiçbir komut modu okumaz. Bu yüzden Deskody bu yolda yalnızca kapalı ve liste tekrarı sunar.

Web API yolunda sıra için [Add Item to Playback Queue](https://developer.spotify.com/documentation/web-api/reference/add-to-queue) kullanılır. Beğeni kitaplık izinleri gerektirir. Mevcut bağlantı bu izinleri ve liste izinlerini istemediği için kalp ve listeye kaydetme gösterilmez.

## Şarkı bağlantıları

React ve Rust doğrulayıcıları Spotify `track`, `playlist`, `album` HTTPS bağlantılarını ve karşılık gelen `spotify:` URI’larını kabul eder. `si` gibi paylaşım parametreleri temizlenir. Sahte alan adı, kimlik bilgileri, fazladan yol segmenti ve desteklenmeyen türler reddedilir. Ortak fixture iki dili aynı örneklerle sınar; mevcut ayar alanı ve kullanıcı kuralları korunur.

İsteğe bağlı Web API’de şarkı hedefi `{"uris":["spotify:track:..."]}`, albüm/liste hedefi `{"context_uri":"spotify:..."}` kullanır. [Spotify Start/Resume Playback sözleşmesi](https://developer.spotify.com/documentation/web-api/reference/start-a-users-playback) bu ayrı adaptörü tanımlar; Web API’nin Premium gereksinimi yerel CLI yolu için bir gereksinim değildir.

## Tekrarlanabilir doğrulama

- `npm run test:rust` URI doğrulamasını, kural motorunu ve medya geçişlerini test eder. CLI testleri yerel cihaz doğrulamasını, uzak cihaz etkinken komutun durmasını, geçersiz hedefi ve beklenmeyen yanıtları kapsar.
- `python3 scripts/test-native-spotify.py`: native bundle yolu ve buffer sahipliği kontrolü; oynatma yapmaz.
- `python3 scripts/test-native-spotify.py --live spotify:track:4LhgwcTWwJQc6DFTkLXVEc --seed spotify:playlist:37i9dQZF1EIWSf6WayhJZ9`: **üretim Rust fonksiyonunu** çağıran örnek program, önce farklı içerik başlatan seed, gerçek Spotify ve geçici normal/tam ekran uygulama pencereleri. Spotify aktivasyon bildirimi veya polling’de Spotify ön planda görülürse test başarısızdır; eski testi geçiren “odağı geri getir” davranışı artık kabul edilmez. Host ayrıca pencerenin/Space’in/ön uygulamanın korunmasını kontrol eder. Test sırasında kullanıcı tıklaması/üçüncü uygulama aktivasyonu da başarısızlık sayılır.

Canlı test oturum açılmış Spotify ve mevcut Automation izni gerektirir (parça/durum doğrulaması için). Parçayı değiştirir; başlangıçta duraklatılmışsa tekrar duraklatır. Eski kuyruğu/şarkıyı/konumu geri yüklemez. Kuralların testle eşzamanlı komut göndermemesi için Deskody canlı test sırasında kapalı olmalıdır. Bütün Spotify/macOS/çoklu ekran sürümleri için mutlak garanti yerine, test edilen sürüm ve sonuçlar [VALIDATION.md](VALIDATION.md) içinde kaydedilir.
