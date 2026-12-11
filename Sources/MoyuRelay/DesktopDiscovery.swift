import AppKit
import RelayCore

/// Discovery inspects the bundle of a regular, running application, or a known
/// host resolved by Launch Services. It does not enumerate AX trees to guess
/// which unrelated application might contain an AI conversation.
@MainActor
enum DesktopDiscovery {
    struct Host {
        let profile: DesktopProfile
        let url: URL
        let running: Bool
    }
    private struct CacheEntry { let profile: DesktopProfile? }
    private static var cache: [URL: CacheEntry] = [:]

    static func profile(at url: URL, id: String, name: String) -> DesktopProfile? {
        if let entry = cache[url] { return entry.profile }
        if DesktopProfile.knownIDs.contains(where: { $0.caseInsensitiveCompare(id) == .orderedSame }), let known = DesktopProfile.resolve(id: id, name: name) {
            cache[url] = CacheEntry(profile: known)
            return known
        }
        let root = url.appendingPathComponent("Contents/Resources/app")
        let fm = FileManager.default
        let workbench = fm.fileExists(atPath: root.appendingPathComponent("product.json").path) &&
            fm.fileExists(atPath: root.appendingPathComponent("out/vs/workbench").path)
        // Chrome/Edge standalone PWA shims publish their starting URL as static
        // bundle metadata. Ordinary browser tabs do not have their own host ID.
        let shortcut = Bundle(url: url)?.object(forInfoDictionaryKey: "CrAppModeShortcutURL") as? String
        let result = DesktopProfile.resolve(id: id, name: name, codeWorkbench: workbench, shortcutURL: shortcut)
        cache[url] = CacheEntry(profile: result)
        return result
    }

    static func running() -> [Host] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, app.activationPolicy == .regular, let url = app.bundleURL,
                  let id = app.bundleIdentifier,
                  let profile = profile(at: url, id: id, name: app.localizedName ?? id) else { return nil }
            return Host(profile: profile, url: url, running: true)
        }
    }

    static func choices(running: [Host]) -> [Host] {
        var list = running
        var ids = Set(list.map { $0.profile.bundleID.lowercased() })
        for id in DesktopProfile.knownIDs where !ids.contains(id.lowercased()) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
                  let bundle = Bundle(url: url), let actualID = bundle.bundleIdentifier,
                  actualID.caseInsensitiveCompare(id) == .orderedSame,
                  let profile = profile(at: url, id: actualID, name: url.deletingPathExtension().lastPathComponent) else { continue }
            ids.insert(actualID.lowercased())
            list.append(Host(profile: profile, url: url, running: false))
        }
        return list.sorted { ($0.profile.name, $0.profile.bundleID) < ($1.profile.name, $1.profile.bundleID) }
    }
}
