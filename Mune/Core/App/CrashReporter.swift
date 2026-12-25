import Foundation

enum CrashReporter {
    private static let key = "mune_last_crash_report"

    static func record(_ message: String) {
        UserDefaults.standard.set(message, forKey: key)
    }

    static func lastReport() -> String? {
        UserDefaults.standard.string(forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
