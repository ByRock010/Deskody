# Deskody gizlilik politikası

[English](PRIVACY.md) | **Türkçe**

Yürürlük tarihi: 31 Aralık 2026. Bu politika Deskody masaüstü uygulamasını ve Deskody Bridge tarayıcı
eklentisini kapsar.

**Kısaca:** Deskody’nin sunucusu, hesabı, reklamı veya kullanım ölçümü yoktur. Eklenti yalnızca kendi
bilgisayarınızdaki Deskody uygulamasıyla konuşur. Geliştiriciye hiçbir veriniz ulaşmaz.

## Deskody Bridge (tarayıcı eklentisi)

Deskody uygulamanızın eşleştirme anahtarını ayar sayfasına ekleyip kabul edene kadar eklenti hiçbir şey
paylaşmaz. Sonrasında şunları işler:

| Veri | Neden |
| --- | --- |
| Öndeki tarayıcı penceresinde kullandığınız sekmenin adresi ve başlığı. Adresin “?” veya “#” işaretinden sonrası ile içindeki kullanıcı adı ve parola önce çıkarılır. Yerel bir dosyada bu, dosyanın yoludur. | Müzik kurallarınız bir siteye veya belgeye göre çalışabilsin. |
| Başka bir sekmede ses çalıp çalmadığı | Deskody bu sırada müziğinizi duraklatabilsin. |
| YouTube Music sekmenizde çalan: şarkı, sanatçı, kapak adresi, süre, ses düzeyi, beğeni, tekrar ve karıştırma | Oynatıcıyı göstermek ve yönetmek. |
| Deskody’de o bölümü açtığınızda YouTube Music sıranız, listeleriniz, ana sayfa önerileriniz ve şarkı sözleri | Bunları göstermek ve seçtiğinizi yapmak. |
| Eşleştirme anahtarı | Eklentinin ve uygulamanın size ait olduğunu doğrulamak. |

- **Nereye gider:** yalnızca aynı bilgisayardaki Deskody uygulamasına, `127.0.0.1:43827` adresine. Bu
  bağlantı bilgisayarınızdan dışarı çıkmaz. Eklenti anahtarı ve verilerinizi ancak uygulama anahtarı
  bildiğini kanıtladıktan sonra gönderir.
- **Hiçbir zaman paylaşılmayanlar:** gizli sekmeler, tarama geçmişiniz, diğer sayfaların içeriği,
  çerezler, parolalar.
- **Saklananlar:** eşleştirme anahtarı tarayıcınızda, eklentinin kendi deposunda durur. Bağlantının ve son
  komutun durumu tarayıcı kapanana kadar tutulur. Sekme adresleri ve başlıkları saklanmaz.
- **YouTube Music:** Deskody’de bir düğmeyi kullandığınızda eklenti bunu açık YouTube Music sekmenizde
  yapar. YouTube Music, orada kendiniz tıkladığınızdakine benzer bir istek alır.
- **Kaldırma:** eklentiyi kaldırmak sakladığı her şeyi siler. Kaldırmadan paylaşımı durdurmak için
  Deskody’de tarayıcı köprüsünü kapatın veya eklentiyi devre dışı bırakın.

### Sınırlı kullanım

Chrome API’lerinden alınan bilgilerin kullanımı, Sınırlı Kullanım koşulları dahil
[Chrome Web Store Kullanıcı Verileri Politikası](https://developer.chrome.com/docs/webstore/program-policies/limited-use)’na
uyar. Veriler yalnızca burada anlatılan özellikler için kullanılır. Satılmaz, reklam veya kredi
değerlendirmesi için kullanılmaz, üçüncü taraflara aktarılmaz ve kimse tarafından okunmaz.

## Deskody (masaüstü uygulaması)

**Bilgisayarınızda.** Uygulama, kurallarınızı uygulamak için öndeki uygulamanın adını ve izin verirseniz
penceresinin başlığını, belgesini veya sekme adresini okur. Bunlar bellekte kalır, diske yazılmaz.
Ayarlarınız ve kurallarınız, kurallarınızdaki müziklerin kapakları, Deskody aramasından çaldığınız
müzikler, Deskody favorileriniz ve eşleştirme anahtarı uygulamanın ayar klasöründe saklanır. Notch’taki canlı çubukları açarsanız uygulama, çubuklar
görünürken müzik oynatıcınızın sesini ölçer; ses kaydedilmez ve gönderilmez.

**İnternette.** Uygulama aşağıdaki servislere bağlanır. Her bağlantıda olduğu gibi IP adresinizi görürler:

| Servis | Ne zaman | Ne gönderilir |
| --- | --- | --- |
| GitHub | Açılıştan kısa süre sonra, altı saatte bir ve güncellemeleri denetlediğinizde (macOS) | En yeni sürümü soran bir istek |
| YouTube Music | Deskody’de orada arama yaptığınızda | Arama metniniz ve arayüz diliniz; hesabınız gönderilmez |
| YouTube ve Spotify kapak sunucuları | Bir kapak gösterildiğinde | Kapağın adresi |
| Spotify Web API | Yalnızca ayarlardan bağlarsanız | Spotify oturumunuzla aramanız ve oynatıcı komutlarınız |

Spotify oturumunuz macOS Anahtar Zinciri gibi sistemin güvenli deposunda saklanır. Kurallarınız, pencere
başlıkları ve sekme adresleri bu servislere hiçbir zaman gönderilmez. Servislerin kendi politikaları
geçerlidir: [GitHub](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement),
[Google](https://policies.google.com/privacy), [Spotify](https://www.spotify.com/legal/privacy-policy/).

**Kaldırma.** Ayarlardan Spotify bağlantısını kesin, uygulamayı ve ayar klasörünü silin (macOS’ta
`~/Library/Application Support/dev.musicoptimizer.desktop`).

## Değişiklikler ve iletişim

Değişiklikler bu sayfada yeni bir tarihle yayımlanır; eski sürümleri
[geçmişte](https://github.com/ByRock010/Deskody/commits/main/PRIVACY.tr.md) görebilirsiniz. Sorularınızı
[GitHub Issues](https://github.com/ByRock010/Deskody/issues) üzerinden sorun. Oradaki yazılar herkese
açıktır; kişisel verilerinizi veya eşleştirme anahtarınızı paylaşmayın.

Deskody bağımsız bir projedir. Google, YouTube, Spotify veya Apple ile bağlantısı yoktur.
