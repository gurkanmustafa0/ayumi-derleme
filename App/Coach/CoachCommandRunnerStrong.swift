import Foundation
#if canImport(SharedKernel)
import SharedKernel
#endif
#if canImport(SyncContracts)
import SyncContracts
#endif
#if canImport(MemoryAI)
import MemoryAI
#endif






extension CoachCommandRunner {
    func runStrong(_ c: CoachCommand) -> String? {
        switch c.kind {
        case .setRealDataToClaude:
            guard let link, let on = c.bool("on") else { return "Claude bağlantısı burada açık değil." }
            if on, !link.isPaired { return "Önce Claude bağlantısını kur (kurulum satırını yalnız sen yapıştırırsın)." }
            link.realDataToClaude = on
            return nil
        case .setBridgeWrites:
            guard let link, let on = c.bool("on") else { return "Claude bağlantısı burada açık değil." }
            if on, !link.isPaired { return "Önce Claude bağlantısını kur." }
            link.writesAllowed = on
            return nil
        case .setBridgeShare:
            guard let link, let on = c.bool("on") else { return "Claude bağlantısı burada açık değil." }
            let part: ClaudeLink.Share
            switch c.string("part") {
            case "plan": part = .plan
            case "tus": part = .study
            case "takvim": part = .calendar
            case "notlar": part = .notes
            default: return "Bölüm anlaşılamadı."
            }
            if on { link.share.insert(part) } else { link.share.remove(part) }
            return nil
        case .unpairBridge:
            guard let link else { return "Claude bağlantısı burada açık değil." }
            guard link.isPaired else { return "Bu cihaz zaten bağlı değil." }
            link.unpair()
            return nil
        case .setDeviceSync:
            guard let sync, let on = c.bool("on") else { return "Eşitleme burada açık değil." }


            sync.setEnabled(on)
            if on { _ = open?("koc") }
            return sync.problem
        case .setChatSync:
            guard let sync, let on = c.bool("on") else { return "Eşitleme burada açık değil." }
            sync.setChatEnabled(on)
            return nil
        case .resetSync:
            guard let sync else { return "Eşitleme burada açık değil." }
            return sync.resetState() ? nil : (sync.problem ?? "Sıfırlanamadı.")
        case .syncRecovery:
            guard let sync else { return "Eşitleme burada açık değil." }
            guard sync.serverWiped != nil || sync.joinWaiting != nil else {
                return "Şu an sunucu silinmesinden sonra beklenen bir seçim yok."
            }
            switch c.string("choice") {
            case "katil":
                guard sync.joinWaiting != nil else { return "Bu seçim şu an sorulmuyor." }
                sync.joinServer()
            case "yenidenyukle":
                guard sync.serverWiped != nil else { return "Bu seçim şu an sorulmuyor." }
                sync.restartFromThisDevice()
            case "bastansec":
                sync.startOverWithChoice()
                _ = open?("koc")
            case "katilma", "yukleme":
                sync.leaveAfterWipe()
            default:
                return "Seçim anlaşılamadı."
            }
            return sync.problem
        case .syncResolve:
            guard let sync, let module = Self.syncModule(c.string("part")) else { return "Eşitleme burada açık değil." }
            guard sync.questions.contains(module) else { return "\(PilotDocumentRules.title(module)) için bekleyen bir soru yok." }


            sync.resolve(module, keepingOtherDevice: c.string("keep") == "oteki", seen: sync.shown(module))
            return sync.problem
        case .restorePreviousCopy:
            guard let restorePrevious else { return "Veri ve yedek burada açık değil." }
            let module: OwnerModule
            switch c.string("part") {
            case "plan": module = .coach
            case "yasam": module = .life
            case "tus": module = .study
            case "notlar": module = .memoryAI
            default: return "Bölüm anlaşılamadı."
            }
            return restorePrevious(module)
        case .wipeServer, .syncFirstStart:

            return "Bu adım burada yapılamıyor; Claude bağlantısı ekranından yap."
        default:
            return "Bu işlem bu sürümde yapılamıyor."
        }
    }




    func runStrongAwaited(_ c: CoachCommand) async -> String? {
        switch c.kind {
        case .wipeServer:
            guard let link else { return "Claude bağlantısı burada açık değil." }
            guard link.isPaired else { return "Bu cihaz bağlı değil; sunucudaki verileri silmek için önce bağlan." }
            let why = await link.wipeServer()
            _ = open?("koc")
            return why
        case .syncFirstStart:
            guard let sync else { return "Eşitleme burada açık değil." }
            guard sync.firstLook != nil else {
                return "Önce iki taraf gösterilmeli: Claude bağlantısı → Cihaz eşitleme'yi aç, sonra seç."
            }
            let choice: SyncFirstChoice
            switch c.string("choice") {
            case "bu": choice = .thisDevice
            case "oteki": choice = .otherDevice
            case "birlestir": choice = .merge
            default: return "Seçim anlaşılamadı."
            }
            let why = await sync.startFirst(choice)
            _ = open?("koc")
            return why
        default:
            return run(c)
        }
    }

    static func syncModule(_ part: String?) -> SyncModule? {
        switch part {
        case "plan": return .coach
        case "yasam": return .life
        case "tus": return .study
        case "notlar": return .memoryAI
        case "sohbetler": return .coachChat
        default: return nil
        }
    }
}






enum CoachStrongBackup {
    static func make(_ store: PilotFileStore) -> String? {
        do {
            let data = try store.exportAll(supportedSchema: PilotDocumentRules.supportedSchema,
                                           validators: PilotDocumentRules.validators)
            _ = try store.previewRestore(data, supportedSchema: PilotDocumentRules.supportedSchema,
                                         validators: PilotDocumentRules.validators)


            let folder = store.directory.appendingPathComponent(SyncBackups.coachFolder, isDirectory: true)
            #if os(iOS)
            try SyncBackups.write(data, in: folder, options: [.atomic, .completeFileProtection])
            #else
            try SyncBackups.write(data, in: folder)
            #endif
            return nil
        } catch SyncBackups.WriteError.notReadBack {
            return "Yedek okunarak doğrulanamadı; yapılmadı."
        } catch {
            return "Önce kayıtların yedeği alınamadı; yapılmadı. Veri ve yedek ekranından bak."
        }
    }
}
