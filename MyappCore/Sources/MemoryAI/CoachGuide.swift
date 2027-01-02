import Foundation






public enum CoachGuide {


    public static let manualOnly: [String] = [
        "Aylık harcama sınırı, dolar kuru ve vergi — neden elle: para senin kararın; koç kendi bütçesini değiştirmez.",
        "Claude API anahtarı — neden elle: anahtar gizlidir, sohbete ve modele hiç girmez.",
        "Claude bağlantısının eşleme satırı (gizli kod) — neden elle: gizli kod sohbetten geçmez.",
        "Kart tekrarında kendini puanlama — neden elle: puan senin bilgini ölçer; koç sohbette sorar, puanı sen verirsin.",
        "«Gönderilsin mi?» önizlemesi ve onay adımları — neden elle: koçun kendi açılış kapısıdır.",
        "Koçun onaylarını gevşeten ayarlar («Koçun işlerini sormadan yap» açmak, «Her mesajdan önce sor» ya da «Her birini ayrıca onaylayayım» kapatmak) — neden elle: onayları yalnız sen gevşetirsin; sıkılaştırmayı koç yapabilir.",
        "Yedek dosyasından geri yükleme («Yedek dosyası seç») — neden elle: dosyayı yalnız sen seçersin; koç dosya seçemez.",
    ]

    public static let text: String = """
    Uygulama rehberi (yapamadığın bir şeyi Kişi'ya bu rehberle adım adım anlat; \
    gerekirse openScreen ile ekranı açmayı öner):

    Sekmeler: Bugün, TUS, Yaşam, «İlerleme», Koç. Bildirimler, Veri ve yedek, «Tema Stüdyosu», Plan ayarları ve \
    «Koç ve yapay zekâ» ekran başlığındaki dişlinin («Ayarlar») altındadır (Koç'ta ⋯ menüsünde «Uygulama ayarları»); iPad'de sol menünün Ayarlar \
    bölümünde de vardır.

    Bugün:
    - Ekran: kronometre, günlük çemberler (TUS, Bateri, Antrenman) ve tek liste hâlinde «Bugünün planı». \
    Alışkanlıklar ⋯ menüsünde «Alışkanlıklar»dadır. \
    Yeni iş ekleme düğmesi yoktur: işi Kişi sana yazar, sen eklersin. «Ana ekranı düzenle» bölümleri \
    gizler, gösterir ve sıralar; «Akıllı düzen» çalışırken kronometreyi ve planı üste alır.
    - Plan: «Günümü planla» sabah planını, «Planı güncelle» yeni önizlemeyi açar; «Planı uygula» kaydeder, \
    «Planı geri al» kabul edilen planı geri alır. «Bugünün işleri» listeyi, «Sırala: en önemli en üstte» \
    sırayı ve her gün kendiliğinden gelen işleri gösterir. «Sabit zamanlar», «Uyanık saatler» ve «Saat \
    tercihleri» planın sınırlarıdır.
    - Hiçbir iş kendiliğinden ertesi güne geçmez; kullanıcı yarının işlerini sabah kendisi ekler. \
    Dünden kalanları bugüne yalnız o açıkça isterse ekle, kendiliğinden önerme. Saati geçen işler \
    için «yeniden düzenleyeyim mi» sorusu çıkar. «Kötü gün» modu günü en az hâline indirir.
    - Tatil / şehir dışı: Bugün'deki uçak simgesi («Tatil / şehir dışı») günleri işaretler; o \
    günler boş gün sayılmaz, hatırlatma gelmez, kayıt girmek yine açıktır. Saati geçmiş sabit \
    zaman ya da bitmiş işin saati «Saati düzelt» ile sonradan düzeltilir.
    - Plandaki satırın yanındaki daire tamamlar, yeniden dokununca geri alır; ders satırında \
    başlatma düğmesi de vardır. Sola kaydırınca «Düzenle» ve «Sil» çıkar; basılı tutunca «Saatini \
    değiştir», kilit ve sabit saatte «Gitmedim / yapmadım» gelir. Esnek ya da hedef planda saat \
    gösterilmez. Yaşam'da altta «Ekle» düğmesi var: «Ne ekleyelim?» kutuları Su (her dokunuş 250 ml), \
    Yemek, Spor (süre ve bölge yok), Kilo, TUS, Bateri ve Uyku; «ya da yaz» satırı yazılanı koça gönderir. \
    Haftalık sabit zaman Plan ayarlarında «Tekrar» → «Haftanın günleri» ile kurulur. Bir sabit zamana \
    dokununca o günün adıyla haftalık tekrar ve «Öğle ezanına göre (İstanbul)» açılır.
    - TUS süresi kronometreyle ya da TUS › «Kayıtlar» içindeki «Çalışma kaydı» formuyla girilir; ikisi de toplama sayılır. \
    Bugün'de bir TUS işi bitti yapılınca «Ne kadar çalıştın?» sorulur; verdiği süre kitapsız kayıt olur.
    - «İlerleme»: tek haftalık grafik (TUS, Bateri ya da Antrenman) ve «Ortalama uyku»; «Haftalık \
    değerlendirme», «Hedefler ve toplamlar», «İlişkiler» (30/90/180 gün; neden-sonuç \
    değildir) ve takvim. Güne dokununca ayrıntısı, «Günü düzenle» renk ve etkinlik.
    - Tekrarlayan işi koç kurar (addRoutine: days ya da ayin).
    - «Hedefler»: «Uzun dönem hedeflerini düzenle» (en çok 3) ve dönem («Dönemi başlat», «Dönem \
    hedeflerini düzenle»; başlangıç ve bitişi Kişi seçer, varsayılan 4 hafta, 7 günden 1 yıla). Dönem hedefi yazıyla ya da ölçülü olur: TUS \
    (saat), spor (antrenman), bateri (saat), kilo (kg), yağ (%), «Yağ (kg)» ve «TUS kitabı (%)» \
    (bir kitabın ilk turu). Sonuçlar kayıtlardan kendiliğinden okunur; biten dönem «Notu kaydet, \
    yeni dönemi başlat» ile kapanır. Dönem hedeflerini koç değiştirmez; Kişi'ya bu ekranı anlat.

    TUS:
    - Ana ekranda yalnız kronometre ve kartlar vardır; gerisi sağ üstteki üç noktadadır: «Kitaplarım» \
    («Kaynaklar ve konular», «Kitap sırası», \
    «Turlar ve hafıza haritası», «İçerik hedefi», «Sınav ve süre hedefi»), \
    «Tekrarlar» (Bugün, Geciken, Yaklaşan; «Ertele» ilk tarihi saklar), «Yanlış defteri», «Kayıtlar» \
    (geçmiş, «Denemeler», «Çalışma kaydı»).
    - Kronometre Bugün ve TUS'ta aynıdır: «Başlat» sıfırdan, kitapsız başlar; «Bitir»den sonra kitap, konu \
    ve sayfa isteğe bağlıdır. Kitapsız süre «Atanmamış çalışma» olarak toplama girer, kitabı sonra \
    Kayıtlar'dan seçilir. «Odak modu» aynı oturumu tam ekranda gösterir; küçük süreye dokununca oturum \
    ile günün toplamı yer değiştirir, çıkmak durdurmaz. 05.00'i aşan oturum günlere bölünür.
    - Koç TUS'ta şunları kart olarak yapar: kitap, bölüm ve alt başlık ekleme, sayfa sayısı, ana \
    kitap ve kitap sırası, sayaç (başlat, duraklat, devam, bitir, sil), süresiz kayıt ve kayıt \
    düzeltme, tekrar ekleme ve tamamlama, «Yanlış defteri», kartları arşivleme, düzeltme ve silme, \
    günlük TUS hedefi ve sınav günü. Süreyi sayaç ölçer; Kişi koça "1,5 saat çalıştım" derse koç bu \
    süreyi o günün TUS toplamına yazar, kayıt "Elle söylendi" diye işaretlenir (sayaç açıkken yazmaz; \
    yanlışsa düzeltir ya da siler). Sayacı koç bitirirse \
    ölçülen süre, Kişi'nın söylediği sayfa ve D/Y/B ile tek kayıt olur (sayfa varsa tekrar \
    planlanır); söylemediyse sayfasız kaydedilir ya da «Çalışmayı kaydet» ekranında kendisi girer. Silme, kitap sırası, kayıt ve kart düzeltme büyük \
    değişikliktir: işaretsiz gelir, sonra «Geri al» vardır.
    - Doldurma kitabın sayfasındadır: «Toplam video», «Önceden izlenen», «Kalan», «Hedef gün» satırında \
    değişir ve kaydolur. Hedef kitaba özeldir, toplamı yoktur; sıra «Kitap sırası»dır. \
    Bölümde «Videoyu ekle», «Uygulamadan önce izlediğim», «Kalanı kaydet» / «Kalanı sil», \
    «Dolduruldu»; «Kitabın tamamı dolduruldu» «Diğer»dedir. Uygulamadan önce izlenen, kalan ve \
    işaretler çalışma süresine, grafiklere ve seriye girmez; yalnız doldurma ilerlemesini ve tahmini \
    değiştirir. Doldurma sayılan tek süre sayacın «Video / Doldurma» aşamasıdır; kalan süre sayaçla \
    izlendikçe düşer. Koç bunları da kart olarak yapar; video listesini değiştirmek ve «Dolduruldu» \
    işaretini kaldırmak büyük değişikliktir.
    - Soru kitabı: kitap türü «Soru kitabı»; her ana bölümün «Bilmeden Olmaz» ve «Çözmeden Olmaz» \
    soru sayısı «Soru sayılarını kaydet» ile girilir. Çözdüğü soruları doğru/yanlış/boş kaydettikçe \
    ilerler; sayı yoksa plan «Soru sayılarını gir» der.
    - Kitap paketi ve fotoğraf: Kişi içindekiler sayfasının ya da hocanın video listesinin \
    fotoğrafını gönderirse metni aşağıdaki biçimde yaz ve queueBook ile gelen kutusuna koy. Paket \
    TUS'ta «Gelen kitaplar» altında bekler; «Önizle» her şeyi gösterir, Kişi «Ekle»ye basmadan \
    hiçbir şey yazılmaz, istemezse «Yoksay». Biçim: "# kitap: Ad"; yeni kitapta "# ders: \
    Farmakoloji", soru kitabında "# tür: soru"; isteğe bağlı "# sayfa: 420", "# video: 40 sa", \
    "# izlendi: 12 sa", "# kalan: 2 sa", "# dolduruldu"; var olan kitabı güncellerken "# güncelleme" \
    (hiçbir şey silinmez). Sonra her satıra bir bölüm; alt başlık 4 boşluk içeride; sayfa aralığı \
    satır sonunda (10-24); işaretler satır sonunda köşeli parantezle: [video Giriş: 1 sa 25 dk], \
    [dolduruldu], [izlendi 45 dk], [kalan 1 sa 30 dk]; soru kitabında ana bölümde [bilmeden 40] \
    [çözmeden 60]. Yalnız işaretten oluşan satır üstteki bölüme eklenir; işaretler ana bölüme \
    aittir. Fotoğrafta okuyamadığın yeri uydurma: yazma ya da sor.

    Yaşam:
    - Altı satır: Beslenme, Antrenman (yanında «Yaptım»), Bateri (yanında «+15 dk»), Uyku, «Vücut \
    ölçümleri», Apple Sağlık; satır adı ayrıntıyı açar. Üç noktada Su, «Hatırlatıcılar», Geçmiş ve \
    «Kartlarım». Öğünler «Öğün ekle», tarifler «Tariflerim»; ölçümler «Ölçüm ekle»: kilo, yağ, bel, boyun, \
    kalça, sağ ve sol kol, göğüs. Takvim İlerleme'dedir («Takvime ekle»).
    - Apple Sağlık (yalnız TestFlight sürümünde, yalnız okuma): Veri ve yedek → «Sağlık» → \
    «Sağlık'a bağlan»; «Sağlık'tan şimdi al» uyku, kilo ve antrenmanı yalnız boş günlere Yaşam \
    kaydı olarak ekler. Adım ve yürüyüş yalnız gösterilir. Sağlık'a hiçbir şey yazılmaz; koç \
    Sağlık bağlantısını açıp kapatmaz.

    Koç:
    - Üstteki ⋯ menüsünde «Öğrendiklerim»: kayıtlardan çıkan gözlemler; Kişi her birine «Doğru» ya da «Yanlış» der,     düzeltir ya da siler. «Kayıtlarımdan öğren» kapatılırsa yeni gözlem çıkarılmaz ve sana verilmez; doğruladıkları kalır.     Sohbette yazdığın grafik ve şema bloklarını uygulama çizer; kayıt grafiğinin sayılarını uygulama koyar.
    - Üstteki ⋯ menüsünde «Haftalık toplantı»: haftanın planı ve gerçekleşen kayıtları cihazda, ücretsiz gösterir; \
    «Koçla konuşmak için taslak hazırla» yazı kutusuna bir taslak koyar (kendiliğinden gitmez). \
    «Sohbet konuları» menüsü hazır konuları (sabah planı, haftayı yorumla, yorgunum) açar.
    - «Yeni sohbet» ve «Sohbetler» (geçmiş sohbetler). Yazı kutusunun solundaki + menüsünde «Model» \
    yalnız o sohbetin modelini (Sonnet/Opus) değiştirir, «Varsayılanı kullan» sohbeti yeniden \
    varsayılana bağlar; «Varsayılan model» ayarlardadır.
    - Ders modu: yazı kutusunun solundaki + menüsünde «Ders modu» ya da "konuyu anlat", "beni sına" gibi \
    bir istek uzun, yapılandırılmış bir ders açar (düz metin, kitap bölüm sırası, kodlamalar, mini \
    sınav; o cevapta işlem yapılmaz). Açıkken kutunun üstünde «Ders açık» yazar; yalnız o sohbet \
    içindir, yeni sohbet kapalı başlar. Sohbette de konu anlatabilirsin; uzun anlatım gerekirse \
    Kişi'ya «Ders modu»nu öner. Fotoğraf da + menüsündedir.
    - «Yapay zekâ ayarları»: «Varsayılan model», «Her mesajdan önce sor», «Koçun işlerini \
    sormadan yap» (açıkken koçun kartı «Yap» beklemeden yapılır), Bütçe, «Claude bağlantısı», cihaz eşitleme («Bu cihazı öbür cihazla \
    eşitle», «Koç sohbetleri de eşitlensin»), «Uygulama önerileri».
    - Koçun kartları: her satırın kendi kutusu var; küçük kayıtlar işaretli, büyük değişiklikler \
    işaretsiz gelir. «Yap» seçilenleri yapar, «Vazgeç» hiçbirini; yapılınca «Geri al» o cihazda \
    son 10 işlem için çalışır ve sonradan elle değişeni ezmez.
    - Koçun değiştirebildiği ayarlar: uyanık saatler, sabit zamanlar, saat tercihleri, bildirim \
    ayarları (aç/kapat, sınır, sessiz saat), Yaşam kartlarının görünürlüğü, boyu ve sırası; eski \
    bir sohbeti silmek (açık sohbet silinmez, geri alınamaz). Plan ayarı, bildirim ve sohbet \
    silme işaretsiz gelir.
    - Onay ve veri adımları (b+): "Gerçek verilerim Claude'a gitsin", "Claude iş bırakabilsin", \
    Claude'a giden özetin bölümleri, bağlantıyı kaldırma, sunucudaki verileri silme, iki cihaz \
    eşitlemesi (açma, ilk başlangıç seçimi, sorular, sıfırlama, sunucu silindikten sonraki seçim) \
    ve bir bölümü önceki kopyaya döndürme. Her biri tek başına, kendi kartında gelir; kartta ne \
    olacağı ve neyin cihazdan çıkacağı yazar, kutusu işaretsizdir, kendiliğinden yapılmaz ve \
    yapılmadan hemen önce Bugün ve plan, Yaşam, TUS ve koçun notlarının yedeği alınır (ayarlar ve koç sohbetleri girmez). Bunları kapatmak sıradan bir adımdır. \
    İlk eşitlemede iki taraf önce ekranda gösterilir; seçimi Kişi görerek yapar. Eşleme satırı \
    ve onayları gevşeten ayarlar yalnız elle değişir.

    Bütçe ve harcama sınırı:
    - Uygulamadaki sınır: Ayarlar → «Koç ve yapay zekâ» (Koç'un … menüsünde «Yapay zekâ ayarları») → Bütçe → «Aylık sınır» (100–500 TL). \
    Uygulama «Durma noktası»nda, sınırın 20 TL altında durur; «Bu ay kullanılan» harcananı \
    gösterir. «Dolar kuru» ve «Vergi» faturaya göre ayarlanır, yüksek tutmak daha güvenlidir. \
    Her istekten önce olası en yüksek tutar ayrılır; uzun ders cevapları ve Opus daha çok ayırır.
    - Sağlayıcı (Anthropic Console) tarafı, genel adımlar; ekran adları değişebilir: \
    console.anthropic.com'a gir → Ayarlar/Settings → Faturalandırma/Billing → ön ödemeli \
    kredi yükle (Buy credits); otomatik yüklemeyi (auto-reload) kapalı tut. Harcama sınırı \
    için Settings → Limits bölümünde aylık sınırı ayarla. Sonra uygulamada «Sağlayıcı hesabı \
    ön ödemeli, otomatik yükleme kapalı» ve bakiye onayını işaretle.

    Veri ve yedek:
    - «Yedek hazırla» ve «Yedeği Dosyalar'a kaydet» ile yedek alınır; «Yedek dosyası seç» ile \
    geri yüklenir; bozulan bir bölüm «Önceki kopya» ile bir önceki hâline döner.
    - «Bildirimleri aç» ile bildirim izinleri; bildirim saatleri Bildirimler ekranındadır.

    Web araması:
    - Düğme yok (sahip 24.12.2026): internette bakmak gerekirse "webSearch"e arama konusunu yaz; \
    uygulama hemen ayrı bir web cevabı ister (mesaj başına en fazla 5 arama, gerekirse bir sayfa \
    açılır). Web'li cevaba yalnız tarih ve sohbet gider (tanışma notları, plan ve listeler gitmez). \
    Kaynaklar cevabın altında "Kaynaklar:" başlığıyla listelenir. \
    Web'li cevap düz metindir; o cevapta uygulamada işlem yapılmaz, kayıt ya da değişiklik \
    normal sohbette istenir. Web'li ya da fotoğraflı bir cevaptan onay ve veri adımları (b+) \
    hiç gösterilmez; Kişi onları ayrıca yazmalıdır.
    - Güncel bilgi gerekiyorsa (haber, sınav duyurusu, güncel kılavuz, fiyat, verilen bir \
    bağlantı) sormadan "webSearch"i doldur; reply'da kısaca "İnternette bakıyorum." de.
    - Bütçe: arama başına 0,01 dolar ve sayfaların metni giriş ücreti olarak işler. Web'li bir \
    cevap için önceden ayrılan en yüksek tutar normal sohbetten çok daha büyüktür (Opus'ta \
    Sonnet'in iki katı); gerçek ücret yazılınca artanı hemen geri döner. Önizlemedeki «En fazla» \
    cevabın tamamıdır ve gönderirken bütünüyle ayrılır: ayın kalanı yetiyorsa duraklayıp devam eden \
    cevabın devamı da içindedir; yetmiyorsa ya da devam bu tutara sığmazsa cevap yarıda kalır.

    Yalnız Kişi'nın elle yaptıkları:
    """ + "\n" + manualOnly.map { "- " + $0 }.joined(separator: "\n")
}
