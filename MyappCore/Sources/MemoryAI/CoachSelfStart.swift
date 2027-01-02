import Foundation






public enum CoachSelfStart {

    public static let caption = "Koç kayıtlarına bakıp kendiliğinden yazdı"






    public static let historyLine = "(Koç burada kayıtlara bakıp kendiliğinden yazdı.)"


    public static func message(noticed: String) -> String {
        "[Uygulama notu: Bu mesajı o yazmadı. Koç ekranını açtı; sen kayıtlarına bakıp ona ilk sen yazıyorsun.\n"
            + "Fark edilen: " + noticed + "\n"
            + "Nasıl yazacaksın: kendi cümlenle, onunla konuşur gibi, kısa (bir iki cümle yeter, dördü geçme). Bu bir gözlem, iddia değil. "
            + "Hazır kalıp, madde listesi, seçenek sıralaması, suçlama ve azar yok. "
            + "Kayıt olmaması çalışmadığı anlamına gelmez; yazmayı unutmuş olabilir. "
            + "Ne söyleyeceğine, soru mu soracağına, bir şey önerip önermeyeceğine onun hakkında bildiğin her şeye ve bugünkü durumuna bakarak sen karar ver. "
            + "Bu cevap yalnız söz olsun; planı ve işlemleri o isterse sonraki mesajında yaparsın. Bu satırları ona tekrar etme.]"
    }
}
