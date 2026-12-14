import Foundation

// Use the same bundle discovery API as a consumer instead of opening Info.plist directly.
let url = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true).standardizedFileURL
let fm = FileManager.default
let reserved: Set<String> = ["resources", "contents", "support files"]
let children = try fm.contentsOfDirectory(atPath: url.path)
guard !children.contains(where: { reserved.contains($0.lowercased()) }) else {
    fatalError("Reserved top-level directory changes the app bundle layout")
}
guard let app = Bundle(url: url),
      let identifier = app.bundleIdentifier, !identifier.isEmpty,
      let executable = app.executableURL, executable.lastPathComponent == "ScienceLabAI",
      fm.isExecutableFile(atPath: executable.path),
      let version = app.infoDictionary?["CFBundleShortVersionString"] as? String,
      app.infoDictionary?["CFBundlePackageType"] as? String == "APPL",
      app.infoDictionary?["MinimumOSVersion"] as? String == "16.0",
      app.infoDictionary?["DTPlatformName"] as? String == "iphoneos",
      let family = app.infoDictionary?["UIDeviceFamily"] as? [Int], Set(family) == Set([1, 2])
else { fatalError("Foundation cannot resolve the expected iOS app bundle") }
for key in ["CFBundleIcons", "CFBundleIcons~ipad"] {
    guard let icons = app.infoDictionary?[key] as? [String: Any],
          let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
          let names = primary["CFBundleIconFiles"] as? [String], !names.isEmpty,
          names.contains(where: { name in children.contains { $0.hasPrefix(name) && $0.hasSuffix(".png") } })
    else { fatalError("Missing compiled icon for \(key)") }
    print(key, names)
}
let content = url.appendingPathComponent("LabContent", isDirectory: true)
let manifests = try fm.contentsOfDirectory(atPath: content.appendingPathComponent("Manifests").path)
guard manifests.filter({ $0.hasSuffix(".json") }).count == 20,
      fm.fileExists(atPath: content.appendingPathComponent("Bridge.js").path)
else { fatalError("Missing lab content") }
print("PASS · \(identifier) \(version) · \(executable.lastPathComponent) · iOS 16.0 · iPhone + iPad")
