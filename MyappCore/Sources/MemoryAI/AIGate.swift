


public struct AIGate: Equatable, Sendable {


    public var providerChecked: Bool

    public var ceilingProven: Bool

    public var deviceTestsPassed: Bool


    public var ownerApproved: Bool

    public init(providerChecked: Bool, ceilingProven: Bool, deviceTestsPassed: Bool, ownerApproved: Bool) {
        self.providerChecked = providerChecked
        self.ceilingProven = ceilingProven
        self.deviceTestsPassed = deviceTestsPassed
        self.ownerApproved = ownerApproved
    }


    public static func current(ownerApproved: Bool) -> AIGate {
        AIGate(providerChecked: false, ceilingProven: false, deviceTestsPassed: false, ownerApproved: ownerApproved)
    }









    public static func device(providerChecked: Bool, balanceWithinLimit: Bool, rehearsalPassed: Bool,
                              ownerApproved: Bool) -> AIGate {
        AIGate(providerChecked: providerChecked, ceilingProven: balanceWithinLimit,
               deviceTestsPassed: rehearsalPassed, ownerApproved: ownerApproved)
    }

    public var isOpen: Bool { providerChecked && ceilingProven && deviceTestsPassed && ownerApproved }


    public var missing: [String] {
        var list: [String] = []
        if !providerChecked { list.append("Ayarlar › Onay: \"ön ödemeli, otomatik yükleme kapalı\" işaretlenmedi") }
        if !ceilingProven { list.append("Ayarlar › Onay: \"Yüklü bakiye en fazla …\" (aylık sınır + 20 TL) işaretlenmedi") }
        if !deviceTestsPassed { list.append("Ayarlar › Onay: cihaz denetimi geçmedi (ekran açılınca kendiliğinden yapılır)") }
        if !ownerApproved { list.append("Ayarlar › Onay: \"Riskleri okudum\" işaretlenmedi") }
        return list
    }
}
