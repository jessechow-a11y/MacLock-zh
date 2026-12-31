import Foundation

public enum MacLockL10n {
    public static let locale = Locale(identifier: "zh_CN")

    /// Unit tests keep the English source strings. The app always shows Simplified Chinese.
    public static var usesChinese: Bool {
        let environment = ProcessInfo.processInfo.environment
        if let override = environment["MACLOCK_LANGUAGE"] {
            return override.lowercased().hasPrefix("zh")
        }
        if environment["XCTestConfigurationFilePath"] != nil { return false }
        if environment["XCTestBundlePath"] != nil { return false }
        let process = ProcessInfo.processInfo.processName
        if process.contains("xctest") || process.hasSuffix("PackageTests") { return false }
        let executable = ProcessInfo.processInfo.arguments.first ?? ""
        if executable.contains("/MacLock.app/") || executable.contains("/MacLock-zh.app/") { return true }
        if Bundle.main.bundleIdentifier == ActiveLockState.appBundleIdentifier { return true }
        if Bundle.main.bundleURL.pathExtension == "app" { return true }
        return false
    }

    public static func text(_ key: String) -> String {
        guard usesChinese else { return key }
        let value = chineseBundle.localizedString(forKey: key, value: key, table: "Localizable")
        return value
    }

    public static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: text(key), locale: usesChinese ? locale : Locale(identifier: "en_US_POSIX"), arguments: arguments)
    }

    public static func dateTime(_ date: Date) -> String {
        guard usesChinese else {
            return date.formatted(date: .abbreviated, time: .shortened)
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter.string(from: date)
    }

    public static func displayMessage(_ message: String) -> String {
        switch message {
        case "Accepted", "accepted":
            return text("Accepted")
        case "Already active through a later deadline":
            return text("Already active through a later deadline")
        case "deadline mismatch":
            return text("deadline mismatch")
        default:
            return text(message) == message ? message : text(message)
        }
    }

    private static var chineseBundle: Bundle {
        if let bundle = lprojBundle(in: .main) { return bundle }
        if let bundle = lprojBundle(in: coreBundle) { return bundle }
        return .main
    }

    private static var coreBundle: Bundle {
        Bundle(for: BundleToken.self)
    }

    private static func lprojBundle(in bundle: Bundle) -> Bundle? {
        if let url = bundle.url(forResource: "zh-Hans", withExtension: "lproj"),
           let localized = Bundle(url: url)
        {
            return localized
        }
        if let url = bundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: "zh-Hans.lproj") {
            return Bundle(url: url.deletingLastPathComponent())
        }
        if let resources = bundle.resourceURL {
            let nested = resources.appendingPathComponent("MacLock_MacLockCore.bundle")
            if let url = Bundle(url: nested)?.url(forResource: "zh-Hans", withExtension: "lproj"),
               let localized = Bundle(url: url)
            {
                return localized
            }
        }
        if let executable = Bundle.main.executableURL {
            let resources = executable
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/zh-Hans.lproj")
            if let localized = Bundle(url: resources) {
                return localized
            }
        }
        return nil
    }
}

private final class BundleToken {}
