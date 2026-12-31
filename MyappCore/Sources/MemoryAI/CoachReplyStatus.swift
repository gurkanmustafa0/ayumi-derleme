import Foundation





public enum CoachReplyStatus {
    public enum Plan: Equatable, Sendable {

        case none

        case unchecked

        case unusable

        case proposed

        case applied
    }




    public static func header(_ plan: Plan) -> String? {
        switch plan {
        case .none, .applied: return nil
        case .unchecked: return "Koç'un önerisi. Uygulanmadı, kartın durumu denetleniyor:"
        case .unusable: return "Koç'un yazdığı plan uygulanamıyor. Aşağıda anlattıkları gerçekleşmedi, planın değişmedi:"
        case .proposed: return "Koç'un önerisi. Sen uygulamadan hiçbir şey değişmez:"
        }
    }


    public static func caption(cardsWaiting: Bool) -> String? {
        cardsWaiting ? "Aşağıdaki işlem onayını bekliyor; onaylamadan kayıt yapılmaz." : nil
    }




    public static let dropped = "\n\n(Uygulama notu: bu yanıttaki plan ya da işlem alınmadı. Hiçbir kayıt yapılmadı, planın değişmedi.)"


    public static let droppedInPart = "\n\n(Uygulama notu: bu yanıttaki plan ya da işlemlerin bir kısmı alınmadı. Yalnız aşağıdaki kartlarda görünenler geçerli; kartta olmayan hiçbir şey yapılmadı.)"


    public static let coming = "Yanıt geliyor. Henüz hiçbir şey kaydedilmedi, planın değişmedi."
}
