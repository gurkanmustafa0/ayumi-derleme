import Foundation






public enum CoachSelfStart {

    public static let mark = "[Uygulama notu: Bu mesajı o yazmadı."


    public static let caption = "Koç kayıtlarına bakıp kendiliğinden yazdı"

    public static func isOne(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(mark)
    }


    public static func message(noticed: String) -> String {
        mark + " Koç ekranını açtı; sen kayıtlarına bakıp ona ilk sen yazıyorsun.\n"
            + "Fark edilen: " + noticed + "\n"
            + "Nasıl yazacaksın: kendi cümlenle, onunla konuşur gibi, en çok dört cümle. "
            + "Hazır kalıp, madde listesi, seçenek sıralaması, suçlama ve azar yok. "
            + "Kayıt olmaması çalışmadığı anlamına gelmez; kaydetmediği çalışma olabilir. "
            + "Bildiğin bugünkü durumu (uyku, sabit işler, akşam planı) hesaba kat; tek bir somut öneri ya da tek bir soru yeter. "
            + "Bu cevapta plan kurma ve hiçbir kaydı değiştirme; o isterse sonraki mesajında yaparsın. Bu notu ona aktarma.]"
    }
}
