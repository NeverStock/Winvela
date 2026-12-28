# Winvela Kullanım Kılavuzu

[Tüm diller](../../README.md#user-guides)

## Bir bilgisayara bağlanma

1. **⌘N** tuşlarına basın. Bilgisayarın adını veya IP adresini, bağlantı noktasını (genellikle 3389) ve Windows kullanıcı adını girin. Gerekirse `DOMAIN\user` biçimini kullanın.
2. Windows parolanızı girin. Winvela’nın parolayı bu Mac’te hatırlaması için **Giriş bilgilerini Anahtar Zinciri’ne kaydet** seçeneğini açın. Profili **⌘S** ile kaydedin.
3. **Bağlan** düğmesine tıklayın. macOS yerel ağa erişim izni isteyebilir. “**Sertifikayı doğrulayın**” penceresi açılırsa SHA-256 parmak izini güvenilir bir iletişim kanalı üzerinden bilgisayar sahibiyle veya yöneticisiyle doğrulayın. Doğrulayamıyorsanız bağlantıyı iptal edin.
4. **Bir kez bağlan** kayıtlı parmak izini değiştirmez. **Hatırla ve bağlan** doğrulanan parmak izini aynı ana bilgisayarı ve bağlantı noktasını kullanan tüm profiller için kaydeder. Parmak izi değişirse kabul etmeden önce yenisini doğrulayın. Kaydı silmek için bilgisayara sağ tıklayıp **Sertifikayı unut** seçeneğini seçin.

**İçe Aktar** ile Windows App’ten veya `.rdp` dosyalarından bağlantıları seçin. Dosyaları forma da sürükleyebilirsiniz. Kaydetmeden önce adresleri ve hesapları gözden geçirin. Winvela parolaları içe aktarmaz, RemoteApp ve RD Gateway profillerini atlar. Windows App’ten dışa aktarma kullanılamıyorsa `.rdp` dosyalarını kullanın.

## Uzaktan Yardım

**Dosya → Windows davetini denetle…**

`.msrcIncident` (v2) — Davet parolasını girin. Winvela dosyayı bu Mac’te denetler. Bilgisayara bağlanmaz veya parolayı kaydetmez.

**Görüntüleme iste** (SHA-2) — Deneysel. Güvenilir bir ağda veya VPN’de tek bir adres seçin. Windows kullanıcısı izin verdiğinde ekran görünür. **Kontrol iste** düğmesine tıklayın ve Windows kullanıcısının ayrıca onay vermesini bekleyin. Yalnızca görüntüleme moduna dönmek için **Esc** tuşuna basın.

## VNC

**⌘N** → **Protokol** → **VNC**

**VNC** seçeneğini belirleyip sunucu adresini, bağlantı noktasını (genellikle 5900) ve VNC parolasını girin. 1 ile 8 arasında yazdırılabilir ASCII karakteri girin.

Çözünürlüğü sunucu belirler. Ses, paylaşılan pano ve Windows ekran ayarları yalnızca RDP ile kullanılabilir.

Doğrudan VNC bağlantısı oturumu şifrelemez. Güvenilir bir ağ veya VPN ve ayrı bir VNC parolası kullanın.

Önce aynı bilgisayara SSH ile bağlanın. Sunucu anahtarını doğrulayıp kaydedin. **SSH tüneli** alanında parolası kaydedilmiş veya parola gerektirmeyen bir özel anahtar kullanan SSH profilini seçin. VNC sunucusunda yalnızca yerel bağlantılara izin verin. Winvela, SSH üzerinden `127.0.0.1` adresindeki VNC bağlantı noktasına bağlanır. Tünel başarısız olursa doğrudan bağlantı kurmayı denemez.

## SSH ve SFTP

**⌘N** tuşlarına basın. Yerleşik terminali kullanmak için **SSH**, dosyalara göz atmak için **SFTP** seçeneğini belirleyin. Her protokol için ayrı bir profil oluşturun. Sunucu adresini, bağlantı noktasını (genellikle 22) ve kullanıcı adını girin. “**Kimlik doğrulama**” alanında giriş yöntemini seçin.

- Varsayılan seçenek “**Parola**”dır. Sunucu parolasını girin. “**Giriş bilgilerini Anahtar Zinciri’ne kaydet**” seçeneğini açarsanız Winvela, SSH ve SFTP parolalarını ayrı ayrı kaydeder.
- Anahtarla giriş için “**Özel anahtar**” seçeneğini belirleyip “**Anahtar seç…**” düğmesine tıklayın. Genellikle gizli `~/.ssh` klasöründe bulunan özel anahtar dosyasını açın. `.pub` uzantılı dosya açık anahtarı içerir. Özel anahtar şifreliyse her bağlantıda anahtar parolasını girin. Profilde yalnızca anahtarın dosya yolu saklanır. Winvela anahtar parolasını kaydetmez.

“**Bağlan**” düğmesine tıklayın. Sunucu anahtarının SHA-256 parmak izini güvenilir bir iletişim kanalı üzerinden sunucu yöneticisiyle doğrulayın. Aynı adres ve bağlantı noktasında hem SSH hem de SFTP için bu anahtara güvenmek üzere “**Hatırla ve bağlan**” seçeneğini belirleyin. Anahtar değişirse kabul etmeden önce yeni parmak izini doğrulayın. Emin değilseniz bağlantıyı iptal edin.

**SSH** terminalinde Winvela, sunucunun her satırdaki ilk karakteri göstermesini bekler ve ardından diğer karakterleri hemen gösterir. Uzak programlar girişi uyarı vermeden gizleyebilir. Gizli bilgileri yazmadan önce araç çubuğundaki klavye düğmesiyle önizlemeyi kapatın. Bu ayar geçerli oturum boyunca korunur.

**SFTP** penceresinde bir klasörü açmak için çift tıklayın. Bir üst klasöre geçmek için **⌘↑** tuşlarına basın. Mac’teki dosya ve klasörleri seçip sunucuda açık olan klasöre göndermek için “**Yükle**” düğmesine tıklayın. İndirmek için sunucudaki öğeleri seçin, “**İndir**” düğmesine tıklayın ve Mac’te bir klasör seçin. Ayrı öğeler için **⌘**, bir aralık için **Shift** tuşunu basılı tutun.

Her iki yönde boş klasörler dahil tüm alt klasörler aktarılır. Sembolik bağlantıları ve özel dosyaları seçiminizden çıkarın. Aynı adları taşıyan öğelerin bulunmadığı bir hedef seçin. Winvela mevcut verilerin üzerine yazmaz. Aktarım hızını ve kalan süreyi izleyebilir veya aktarımı iptal edebilirsiniz.

## Winvela MCP

**⌘,** → **Yapay zekâ aracıları** → **MCP…**

Yerel aracıların görebileceği bağlantıları seçin. Liste erişimini, her bağlantıyı ve denetimi ayrı ayrı onaylayın. Winvela açık kalsın.

MCP’yi açın ve yapılandırmayı istemcinize kopyalayın. Aracı komut çalıştırabilir ve ekran içeriğini hizmet sağlayıcısına gönderebilir. Bağlantıyı kesmeden denetimi geri almak için **Durdur** düğmesine basın. İzin 5 dakika işlem yapılmadığında veya toplam 15 dakika sonra sona erer.

[Winvela MCP (EN)](../mcp.md)

## Birden fazla masaüstüyle çalışma

Araç çubuğunu açmak için yüzen düğmeye tıklayın. Düğmeyi sürükleyerek taşıyabilirsiniz. Kenar çubuğu simgesi oturumları ve bağlantıları listeler. Çubuğu kapatmak için **Gizle** düğmesine tıklayın veya masaüstünün üzerinde yer ayırmak için çubuğu sabitleyin.

**Ayrı pencerede aç** seçeneğini açarsanız Winvela bir sonraki bağlantıda bu bilgisayarın pencere boyutunu ve konumunu geri yükler. Açık oturumu yeniden bağlanmadan pencereler arasında taşıyabilirsiniz. Ayrı pencereyi kapattığınızda bağlantı oturum listesinde kalır. Sonlandırmak için **Bağlantıyı kes** düğmesine tıklayın. Winvela’dan çıktığınızda tüm bağlantılar kapanır.

| Kısayol | İşlev |
| --- | --- |
| ⌘1 | **Bağlantılar** ekranına dön |
| ⌘F | Etkin Windows oturumuna Ctrl+F gönder veya bağlantı listesinde kayıtlı bilgisayarları ara |
| ⌘, | Tüm pencereler için dili veya paylaşılan pano ayarını değiştir |
| ⌘⇧B | Oturum araç çubuğunu sabitle veya serbest bırak |
| ⌃⌘F | Tam ekrana geç veya tam ekrandan çık |

Araç çubuğundaki **Win** ve **Ctrl Alt Del** düğmeleri ilgili kısayolları Windows’a gönderir. **Metin** modu karakterleri Mac klavye düzenine göre gönderir. Fiziksel tuşlara ve Windows klavye düzenine ihtiyaç duyan uygulamalarda **Tuşlar** modunu seçin.

## Görüntü ve ağ ayarları

**Pencereye sığdır** seçeneği, Retina ölçeğini hesaba katarak kullanılabilir pencere boyutunu piksel cinsinden sunucuya bildirir. Winvela pencereyi yeniden boyutlandırırken görüntüyü ölçekler, ardından sunucu Display Control destekliyorsa yeni çözünürlüğü ister. Çözünürlük sabitse veya bu destek yoksa en boy oranı korunur ve kenarlarda boşluk kalabilir.

**Windows ölçeği** ayarı, yazı ve denetim boyutunu çözünürlükten bağımsız olarak değiştirir. Örneğin %150, 144 DPI değerine karşılık gelir. Profili kaydedip yeniden bağlanın.

**Otomatik (TCP + UDP)** modu TCP ile birlikte UDP de ister. Araç çubuğu kullanılan protokolleri gösterir. Sunucu ilkeleri veya ağ koşulları nedeniyle yalnızca TCP kullanılabilir. Karşılaştırmak için **Yalnızca TCP** seçeneğini seçip yeniden bağlanın ve aynı işlemi aynı çözünürlükte tekrarlayın. RTT, verilerin ağ üzerinden gidip dönme süresini ölçer. Tuşa basılmasıyla görüntünün yenilenmesi arasındaki toplam gecikmeye başka süreler de dahildir.

## Metin, görüntü ve dosya kopyalama

**Paylaşılan Pano** varsayılan olarak açıktır. Kapatmak veya etkin oturumdaki kanalın durumunu görmek için **⌘,** tuşlarına basın. Uzak bilgisayarın ilkeleri metne izin verirken dosyaları engelleyebilir.

- **Mac’ten Windows’a** — Mac’te kopyalayın, uzak oturumda hedefi seçin ve **⌘V** veya **Ctrl+V** tuşlarına basın. Dosyaları Finder’da kopyalayıp Dosya Gezgini’nde bir klasöre yapıştırın.
- **Windows’tan Mac’e** — Etkin oturumda kopyalayın ve Mac’te **⌘V** ile yapıştırın. Dosya ve klasörler için Dosya Gezgini’nde **Kopyala** komutunu veya **Ctrl+C** kısayolunu kullanın. Finder’a yapıştırmadan önce “**Dosyalar hazır**” iletisini bekleyin. O zamana kadar panoda önceki öğe kalabilir. Sağ tıklama menüsü aktarımı başlatmazsa **Ctrl+C** ile yeniden deneyin.

Gösterge aktarım hızını ve tahmini kalan süreyi gösterir. Oturumu değiştirmek, ayarları açmak, pano paylaşımını kapatmak veya başka bir öğe kopyalamak indirmeyi iptal edebilir. Geçici dosyalar ve hedef klasördeki kopya için yer ayırın. 4 GiB ve üzerindeki dosyalar sunucu desteği gerektirir. Göreli yollar en fazla 259 UTF-16 kod birimi içerebilir. Sembolik bağlantılar, özel dosyalar ve yinelenen yollar desteklenmez.

## Ses ve mikrofon

Başlangıçta üç ses seçeneği de kapalıdır. Bilgisayar profilinde ses çalmayı veya mikrofonu açın ve yeniden bağlanın. Mikrofon için macOS izni de gerekir.

Yeniden bağlanmadan değişiklik yapmak için bağlantıdan önce **Oturumda sesi ve mikrofonu yönet** seçeneğini açın. Girişte her iki kanal da hazırlanır. Sesi kapatsanız bile Windows ses verisi göndermeye devam edebilir. Bu trafiği önlemek için oturum içi ses denetimlerini ve ses çalmayı kapalı bırakın.

## Winvela’yı güncelleme

Winvela açıkken GitHub’daki kararlı sürümleri günde bir kez denetler. Arka plan denetimini durdurmak için **Ayarlar** (⌘,) bölümünde **Otomatik güncelleme denetimi** seçeneğini kapatın. İstediğiniz zaman **Winvela** → **Güncellemeleri Denetle…** komutunu kullanabilirsiniz.

Otomatik bildirim, açık oturum veya kaydedilmemiş profil değişikliği yokken **Bağlantılar** ekranına döndüğünüzde görünür. Sürüm notları varsa bunları güncelleme penceresinde kaydırarak özgün dilinde okuyabilirsiniz.

Ertelemek için **Daha Sonra**, yeni sürümü indirip doğrulamak için **Çıkışta Yükle** seçeneğini kullanın. Güncellemenin hazır olduğu bildirilene kadar bekleyin. Hazır bir güncellemeyi iptal etmek için Winvela menüsündeki güncelleme öğesini açıp **Güncellemeyi İptal Et** komutunu seçin.

Oturumlarınızı sonlandırıp Winvela’dan normal şekilde çıkın. Uygulamayı yeniden açtığınızda yeni sürüm çalışır. Güncelleme başarısız olursa Winvela’nın Uygulamalar klasöründe olduğunu ve yazma izninizin bulunduğunu kontrol edin. Kendi derlemeniz için aynı kimlikle imzalanmış bir güncelleme gerekir.

## Yerel veriler

Profiller, hesap adları, ayarlar ve RDP sertifikaları ile SSH sunucu anahtarlarının parmak izleri `~/Library/Application Support/Winvela/` klasöründe tutulur. Pencere konumları için `local.winvela.rdp` tercih alanı kullanılır. Yerleşik Winvela Access hizmeti parolaları macOS Anahtar Zinciri’nde saklar. Anahtar Zinciri istemi yerel giriş bilgileriyle ilgilidir. Sertifika denetimi uzak bilgisayarın kimliğini doğrular.
