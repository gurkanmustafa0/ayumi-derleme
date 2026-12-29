import Foundation



enum DayClock {
    static var zone: String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        let ahead = 10 - utc.component(.hour, from: Date())
        let k = ahead < -12 ? ahead + 24 : ahead

        return k == 0 ? "Etc/GMT" : k > 0 ? "Etc/GMT-\(k)" : "Etc/GMT+\(-k)"
    }
}
