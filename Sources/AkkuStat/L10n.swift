import Foundation

/// Two-language UI (English default, Hungarian). The choice is stored under "lang".
enum Lang {
    static let key = "lang"
    static var isHU: Bool { UserDefaults.standard.string(forKey: key) == "hu" }
    static var locale: Locale { Locale(identifier: isHU ? "hu_HU" : "en_US") }
}

/// L("English", "Magyar")
func L(_ en: String, _ hu: String) -> String { Lang.isHU ? hu : en }

extension Double {
    /// Hours → "2 h 5 m" / "2 ó 5 p"
    var hm: String {
        let m = Int((self * 60).rounded())
        let h = L("h", "ó"), mi = L("m", "p")
        return m >= 60 ? "\(m / 60) \(h) \(m % 60) \(mi)" : "\(m) \(mi)"
    }
}
