import Foundation
import WispCore

/// What goes into a report. How it is written, and what must never be in it, stands in Report.swift.
extension AppState {
    func report(at date: Date = .now, bundle: Bundle = .main) -> Report {
        Report(
            setup: [("Wisp", Self.version(of: bundle)), ("macOS", Self.system), ("Mac", Self.mac)] + permissionLines + connectionLines + switchLines,
            times: ownRecord.times, looks: ownRecord.looks, chosen: ownRecord.chosen, end: ownRecord.end, trouble: ownRecord.trouble, date: date
        )
    }

    /// Whether it is on the clipboard.
    func copyReport() -> Bool { clipboard.write(report().text) }

    private var permissionLines: [(name: String, value: String)] {
        Permissions.Kind.allCases.map { kind in
            (kind.title, permissions.isGranted(kind) ? "on" : permissions.needed.contains(kind) ? "off" : "off, and not needed")
        } + [("Shortcut", "\(shortcutName), \(shortcutWords)")]
    }

    private var shortcutWords: String {
        switch shortcut {
        case .ready: "works"
        case .notAllowed: "needs Accessibility"
        case .voiceOver: "off while VoiceOver is on"
        case .locked: "off while the Mac is locked"
        case .refused: "macOS does not hand it over"
        }
    }

    private var connectionLines: [(name: String, value: String)] {
        let plan = switch connection.plan {
        case .ready?: "signed in"
        case .signedOut?: "not signed in"
        case .missingCLI?: "Claude Code is not installed"
        case .unknown?: "the check failed"
        case nil: "not checked yet"
        }
        let key = switch connection.key {
        case .saved: "saved"
        case .missing: "not saved"
        case .reading: "the Keychain has not answered yet"
        case .unreadable: "the Keychain does not hand it over"
        }
        return [
            ("Connection", connection.kind.title + (connection.choice == nil ? ", not settled yet" : "")), ("Claude plan", plan), ("API key", key),
            ("Model", connection.kind == .other ? otherModelLine : model.rawValue),
        ]
    }

    /// Without its name, which can be one that the person gave to a model of their own.
    private var otherModelLine: String {
        let other = connection.other
        let sight = switch other.model?.seesPictures {
        case true?: ", sees pictures"
        case false?: ", sees no pictures"
        case nil: other.model == nil ? ", none chosen" : ""
        }
        return "another one, through " + other.provider.name + sight
    }

    private var switchLines: [(name: String, value: String)] {
        let microphone = ears.choice.microphone == nil ? "the Mac's microphone" : ears.missingMicrophone == nil ? "a chosen one" : "a chosen one that is not connected"
        return Switch.allCases.map { ($0.title, $0.isOn(in: defaults) ? "on" : "off") } + [
            ("Beside the pointer", isHidden ? "hidden" : "shown"), ("Listens with", microphone), ("List of questions", diary.isOn ? "on" : "off"),
            ("Claude Code uses Wisp", !door.isOn ? "off" : door.problem == nil ? "on" : "on, but it cannot get in"),
        ]
    }

    // MARK: - Versions

    /// Its number stays the same from build to build, so the day of the build says which one runs.
    private static func version(of bundle: Bundle) -> String {
        let number = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
        let built = (try? bundle.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return number + (built.map { ", built \(Report.day($0))" } ?? "")
    }

    private static var system: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion) (\(reading("kern.osversion")))"
    }

    private static var mac: String { "\(reading("hw.model")), \(reading("machdep.cpu.brand_string"))" }

    private static func reading(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return "unknown" }
        return String(cString: bytes)
    }
}
