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
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    metin
    """ + "\n" + manualOnly.map { "- " + $0 }.joined(separator: "\n")
}
