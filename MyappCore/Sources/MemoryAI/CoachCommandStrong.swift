import Foundation
import SharedKernel








extension CoachCommand {

    static let shareParts = ["plan", "tus", "takvim", "notlar"]

    static let syncRecoveries = ["katil", "katilma", "bastansec", "yenidenyukle", "yukleme"]
    static let syncSides = ["bu", "oteki"]
    static let syncFirstChoices = ["bu", "oteki", "birlestir"]

    static let recordParts = ["plan", "yasam", "tus", "notlar"]
    static let syncParts = recordParts + ["sohbetler"]


    public static let strongKinds: Set<Kind> = [.setRealDataToClaude, .setBridgeWrites, .setBridgeShare, .unpairBridge,
                                         .wipeServer, .setDeviceSync, .setChatSync, .resetSync, .syncRecovery,
                                         .syncResolve, .syncFirstStart, .restorePreviousCopy]


    static let consentSwitches: Set<Kind> = [.setRealDataToClaude, .setBridgeWrites, .setBridgeShare, .setDeviceSync,
                                             .setChatSync]


    var strongTier: Tier? {
        guard Self.strongKinds.contains(kind) else { return nil }
        if Self.consentSwitches.contains(kind), bool("on") == false { return .a }
        return .bPlus
    }


    func checkedStrong() -> CoachCommand? {
        func make(_ args: [String: JSONValue] = [:]) -> CoachCommand { CoachCommand(kind: kind, args: args) }
        switch kind {
        case .setRealDataToClaude, .setBridgeWrites, .setDeviceSync, .setChatSync:
            guard let on = bool("on") else { return nil }
            return make(["on": .bool(on)])
        case .setBridgeShare:
            guard let part = choice("part", Self.shareParts), let on = bool("on") else { return nil }
            return make(["part": .string(part), "on": .bool(on)])
        case .unpairBridge, .wipeServer, .resetSync:
            return make()
        case .syncRecovery:
            guard let c = choice("choice", Self.syncRecoveries) else { return nil }
            return make(["choice": .string(c)])
        case .syncResolve:
            guard let part = choice("part", Self.syncParts), let keep = choice("keep", Self.syncSides) else { return nil }
            return make(["part": .string(part), "keep": .string(keep)])
        case .syncFirstStart:
            guard let c = choice("choice", Self.syncFirstChoices) else { return nil }
            return make(["choice": .string(c)])
        case .restorePreviousCopy:
            guard let part = choice("part", Self.recordParts) else { return nil }
            return make(["part": .string(part)])
        default:
            return nil
        }
    }

    static func partName(_ part: String?) -> String {
        ["plan": "Bugün ve plan", "yasam": "Yaşam", "tus": "TUS", "notlar": "Koçun notları",
         "sohbetler": "Koç sohbetleri", "takvim": "Takvim"][part ?? ""] ?? (part ?? "")
    }


    func lineStrong() -> String {
        let onOff = bool("on") == true ? "aç" : "kapat"
        switch kind {
        case .setRealDataToClaude:
            return "\"Gerçek verilerim Claude'a gitsin\": \(onOff)"
        case .setBridgeWrites:
            return "\"Claude iş bırakabilsin\": \(onOff)"
        case .setBridgeShare:
            let part = ["plan": "Plan", "tus": "TUS kayıtları", "takvim": "Takvim", "notlar": "Notlar"][string("part") ?? ""] ?? ""
            return "Claude'a giden özette \(part): \(onOff)"
        case .unpairBridge:
            return "Claude bağlantısını bu cihazdan kaldır"
        case .wipeServer:
            return "Sunucudaki özeti, bekleyen işleri ve eşitleme kopyalarını sil (geri alınamaz)"
        case .setDeviceSync:
            return "İki cihaz eşitlemesi: \(onOff)"
        case .setChatSync:
            return "Koç sohbetleri de eşitlensin: \(onOff)"
        case .resetSync:
            return "Eşitleme kaydını sıfırla (önce yedek)"
        case .syncRecovery:
            let c = ["katil": "Bu cihazdaki verilerle katıl", "katilma": "Katılma, eşitlemeyi kapat",
                     "bastansec": "Baştan seç: iki tarafı göster", "yenidenyukle": "Bu cihazdakileri yeniden yükle",
                     "yukleme": "Hiçbir şey yükleme, eşitlemeyi kapat"][string("choice") ?? ""] ?? ""
            return "Sunucu silindikten sonra: \(c)"
        case .syncResolve:
            let keep = string("keep") == "oteki" ? "öteki cihazdakini al" : "bu cihazdakini koru"
            return "Eşitleme sorusu, \(Self.partName(string("part"))): \(keep)"
        case .syncFirstStart:
            let c = ["bu": "Bu cihazdakiler geçerli olsun", "oteki": "Öteki cihazdakiler geçerli olsun",
                     "birlestir": "Birleştir"][string("choice") ?? ""] ?? ""
            return "İlk eşitleme: \(c)"
        case .restorePreviousCopy:
            return "\(Self.partName(string("part"))): önceki kopyaya dön"
        default:
            return kind.rawValue
        }
    }



    public var consentText: String? {
        guard tier == .bPlus else { return nil }
        let backup = " Önce Bugün ve plan, Yaşam, TUS ve koçun notlarının yedeği bu cihazda alınır (ayarlar ve koç sohbetleri bu yedeğe girmez)."
        let text: String
        switch kind {
        case .setRealDataToClaude:
            text = "Açınca seçtiğin bölümlerin özeti (plan, liste, TUS kayıtları, takvim, koçun notları) ve Claude'un " +
                "bıraktığı işlerin sonucu kendi Cloudflare sunucundan geçer; şifrelenmez. API anahtarı, harcama defteri " +
                "ve fotoğraflar gitmez. İstediğin an kapatırsın; kapatınca sunucudaki son özet silinir."
        case .setBridgeWrites:
            text = "Claude'a açıkça \"gönder\" dediğin her iş bu cihazda onay beklemeden yapılır: görev, su, öğün, " +
                "uyku, gün planı, düzeltme ve silme dahil (sahip kararı 23.12.2026). Silinen geri gelmez. " +
                "Plan paylaşımı açık olmalı."
        case .setBridgeShare:
            text = "\(Self.partName(string("part"))) bölümünün özeti bundan sonra Claude'a giden metne eklenir ve " +
                "sunucudan şifresiz geçer. Kayıtların aslı cihazda kalır."
        case .unpairBridge:
            text = "Bu cihaz sunucudan ayrılır; anahtarı silinir, \"Gerçek verilerim Claude'a gitsin\" ve \"Claude iş " +
                "bırakabilsin\" kapanır. Sunucudaki veriler durur; yeniden bağlanmak için kurulum satırını elle yapıştırırsın."
        case .wipeServer:
            text = "Sunucudaki özet, Claude'un bıraktığı işler ve eşitleme kopyaları silinir, bağlantı kaldırılır. Bu " +
                "geri alınamaz. Kayıtların aslı bu cihazda kalır."
        case .setDeviceSync:
            text = "Kayıtlarının şifresiz kopyası kendi sunucundan öbür cihazına gider. İlk kez açılıyorsa önce iki " +
                "taraf gösterilir; hangisinin geçerli olacağını Claude bağlantısı ekranında sen seçersin."
        case .setChatSync:
            text = "Koç sohbetlerinin metni de sunucudan öbür cihaza gider (fotoğraflar gitmez)."
        case .resetSync:
            text = "Eşitleme kaydı silinir; bir sonraki açılış ilk eşitleme gibi olur ve iki tarafı yeniden görürsün. " +
                "Kayıtların silinmez."
        case .syncRecovery:
            text = "Sunucu silindikten sonra ne olacağını seçer: \"katıl\" ve \"yeniden yükle\" bu cihazdaki kayıtları " +
                "sunucuya yeniden gönderir; \"baştan seç\" iki tarafı yeniden gösterir; diğerleri eşitlemeyi kapatır."
        case .syncResolve:
            text = string("keep") == "oteki"
                ? "\(Self.partName(string("part"))) için öteki cihazdaki hâl buraya gelir; bu cihazdaki kenara alınır, silinmez."
                : "\(Self.partName(string("part"))) için bu cihazdaki hâl kalır ve öteki cihaza gider; oradaki kenara alınır."
        case .syncFirstStart:
            text = "İlk eşitleme bu seçimle başlar ve kayıtların sunucudan öbür cihaza gider. Değişen taraf silinmez, " +
                "kenara alınır."
        case .restorePreviousCopy:
            text = "\(Self.partName(string("part"))) bölümü son kayıttan önceki kopyaya döner; sonrasındaki değişiklikler " +
                "görünmez olur. Şimdiki dosya silinmez. Hiçbir şey cihazdan çıkmaz."
        default:
            return nil
        }
        return text + backup
    }
}
