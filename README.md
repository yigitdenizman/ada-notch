# Ada

MacBook çentiğini iPhone'daki Dinamik Ada gibi kullanan küçük bir macOS uygulaması.

Fareyi çentiğin üstüne getirince ada açılır, çekince kapanır.

## Özellikler

- **Müzik:** YouTube Music, Spotify, Apple Music ve macOS'a bilgi veren diğer oynatıcılar. Kapak, ilerleme çubuğu ve oynatma düğmeleri.
- **Zamanlayıcı:** 5, 10, 25 dakika veya 1 saat. Geri sayım çentiğin yanında görünür.
- **Dosya rafı:** Dosyayı çentiğe sürükleyip bırak, AirDrop ile gönder veya başka bir pencereye sürükle.
- **Pil:** Şarja takınca, çıkarınca ve pil %20 ile %10'a inince kısa bildirim.
- **Şeffaf görünüm:** Liquid Glass zemin. Dişli menüsünden siyaha çevrilebilir.
- **Açılışta başlama:** Dişli menüsünden açılıp kapanır.

## Gereksinimler

- Çentikli, Apple Silicon işlemcili bir MacBook
- macOS 26 veya üstü
- Xcode Komut Satırı Araçları (`xcode-select --install`)

## Kurulum

```bash
./build.sh install
```

Uygulamayı derler, `~/Applications/Ada.app` olarak kurar ve başlatır. İlk açılışta kendini açılış öğelerine ekler.

Yalnızca derlemek için `./build.sh`, test kancalarıyla derlemek için `./build.sh debug`.

## Dosyalar

| Dosya | Görevi |
| --- | --- |
| `Sources/main.swift` | Pencere, fare ve sürükleme takibi, dişli menüsü |
| `Sources/Island.swift` | Adanın o an ne göstereceği ve boyutları |
| `Sources/Views.swift` | Arayüz ve animasyonlar |
| `Sources/Music.swift` | Çalan şarkı ve oynatma komutları |
| `Sources/Tray.swift` | Dosya rafı ve AirDrop |
| `Sources/Countdown.swift` | Zamanlayıcı |
| `Sources/Battery.swift` | Pil izleme |
| `Resources/*.js` | macOS'un "şu an çalan" bilgisine erişen yardımcılar |

## Bilinen sınırlar

- Müzik bilgisi Apple'ın belgelenmemiş MediaRemote çatısından gelir. Bir macOS güncellemesi bu kısmı bozabilir.
- Ada, çentiğin hemen yanındaki menü çubuğu öğelerinin üstüne gelebilir.
- Uygulama Apple tarafından onaylanmış bir sertifikayla imzalı değildir, bu yüzden kaynak koddan derlenmelidir.

## Lisans

[MIT](LICENSE)
