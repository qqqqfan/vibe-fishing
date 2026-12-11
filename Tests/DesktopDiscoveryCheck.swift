import AppKit
import RelayCore

// Integration smoke test: real application metadata, no accessibility permission,
// window inspection, client launch or message submission. See README to run.
@main struct DesktopDiscoveryCheck {
    @MainActor static func main() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        let fake = tmp.appendingPathComponent("Unlisted Editor.app")
        let root = fake.appendingPathComponent("Contents/Resources/app")
        try fm.createDirectory(at: root.appendingPathComponent("out/vs/workbench"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: root.appendingPathComponent("product.json"))
        precondition(DesktopDiscovery.profile(at: fake, id: "tests.unlisted", name: "Future")?.adapter == .workbenchAX)
        let nonEditor = tmp.appendingPathComponent("Unrelated.app/Contents/Resources/app")
        try fm.createDirectory(at: nonEditor, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: nonEditor.appendingPathComponent("product.json"))
        precondition(DesktopDiscovery.profile(at: tmp.appendingPathComponent("Unrelated.app"), id: "tests.other", name: "Mail") == nil)
        print("PASS: unlisted workbench and unrelated app bundle")
        let hosts = DesktopDiscovery.choices(running: DesktopDiscovery.running())
        for (id, adapter) in [("com.google.GeminiMacOS", DesktopProfile.Adapter.chatAX), ("com.google.antigravity", .workbenchAX), ("com.google.antigravity-ide", .workbenchAX)] {
            guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil else { print("SKIP not installed: \(id)"); continue }
            precondition(hosts.contains { $0.profile.bundleID.caseInsensitiveCompare(id) == .orderedSame && $0.profile.adapter == adapter })
            print("PASS: installed host appears in picker: \(id)")
        }
    }
}
