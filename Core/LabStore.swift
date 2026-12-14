import SwiftUI
import CryptoKit

@MainActor
final class LabStore: ObservableObject {
    @Published private(set) var catalog = [Experiment]()
    @Published private(set) var books = [String: Notebook]()
    @Published private(set) var files = [String: URL]()
    @Published private(set) var busy = Set<String>()
    @Published var notice: String?
    @Published var settings = Settings.saved()
    private(set) var db: Database?
    static var resources: URL { Bundle.main.bundleURL.appendingPathComponent("LabContent") }
    private let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]

    init() {
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let decoder = JSONDecoder()
            let data = try Data(contentsOf: Self.resources.appendingPathComponent("Knowledge/library.json"))
            db = try Database(path: root.appendingPathComponent("Science.sqlite").path,
                              references: decoder.decode([Reference].self, from: data))
            let manifests = try fm.contentsOfDirectory(at: Self.resources.appendingPathComponent("Manifests"), includingPropertiesForKeys: nil)
            catalog = try manifests.filter { $0.pathExtension == "json" }.map {
                try decoder.decode(Experiment.self, from: Data(contentsOf: $0))
            }.sorted { $0.order < $1.order }
            for item in catalog {
                books[item.id] = try db?.load(item.id)
                for release in releases(item) {
                    let url = file(item, release)
                    if fm.fileExists(atPath: url.path) { files[item.id] = url; break }
                }
            }
        } catch { notice = error.localizedDescription }
    }

    func studioFile(_ mode: String) -> URL {
        root.appendingPathComponent("studio-\(mode).json")
    }

    func exchange(excluding lab: Experiment) -> [[String:Any]] {
        var items: [(Date, [String:Any])] = []
        for other in catalog where other.id != lab.id {
            for point in book(other).samples.suffix(20).reversed() where point.value.isFinite {
                items.append((point.date, ["origin": other.name, "quantity": String(point.quantity.prefix(64)),
                                           "unit": String(point.unit.prefix(24)), "value": point.value]))
            }
        }
        return items.sorted { $0.0 > $1.0 }.map { $0.1 }
    }

    func book(_ lab: Experiment) -> Notebook { books[lab.id] ?? Notebook() }
    func edit(_ lab: Experiment, _ body: (inout Notebook) -> Void) {
        var b = book(lab)
        body(&b)
        do {
            guard let db else { throw LabError("记录库未就绪") }
            try db.save(b, id: lab.id)
            books[lab.id] = b
        } catch { notice = error.localizedDescription }
    }

    func releases(_ lab: Experiment) -> [Release] {
        guard lab.provider == "PhET", let hash = lab.sha256 else { return [] }
        return [Release(version: lab.version, sha256: hash, url: lab.url)] + [lab.previous].compactMap { $0 }
    }
    func version(_ lab: Experiment) -> String {
        lab.bundled ? lab.version : files[lab.id]?.deletingLastPathComponent().lastPathComponent ?? lab.version
    }
    private func file(_ lab: Experiment, _ release: Release) -> URL {
        root.appendingPathComponent("Labs/\(lab.id)/\(release.version)/index.html")
    }
    func ready(_ lab: Experiment) -> Bool { lab.bundled || !lab.offline || files[lab.id] != nil }
    nonisolated static func verify(_ data: Data, _ release: Release) throws {
        guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == release.sha256 else {
            throw LabError("文件与受信任的 \(release.version) 版本不符，已阻止载入。")
        }
    }
    func entry(_ lab: Experiment) throws -> URL {
        if lab.studioMode != nil, let hash = lab.sha256 {
            let directory = Self.resources.appendingPathComponent("Studio")
            let files = try JSONDecoder().decode([String:String].self, from: Data(contentsOf: directory.appendingPathComponent("hashes.json")))
            guard files["index.html"] == hash else { throw LabError("工作台版本不匹配") }
            for (name, digest) in files {
                let path = directory.appendingPathComponent(name)
                try Self.verify(Data(contentsOf: path), Release(version: lab.version, sha256: digest, url: path))
            }
            return directory.appendingPathComponent("index.html")
        }
        if !lab.offline { return lab.url }
        guard let release = releases(lab).first(where: { $0.version == version(lab) }),
              let url = lab.bundled ? Self.resources.appendingPathComponent("Simulations/\(lab.id)/index.html") : files[lab.id]
        else { throw LabError("请先下载资源") }
        try Self.verify(Data(contentsOf: url), release)
        return url
    }
    func install(_ lab: Experiment, release: Release, imported: URL? = nil) async {
        guard !lab.bundled, releases(lab).contains(release), busy.insert(lab.id).inserted else { return }
        defer { busy.remove(lab.id) }
        do {
            let content: Data
            if let imported {
                let granted = imported.startAccessingSecurityScopedResource()
                defer { if granted { imported.stopAccessingSecurityScopedResource() } }
                guard (try imported.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) < 32_000_000 else {
                    throw LabError("文件过大")
                }
                content = try Data(contentsOf: imported)
            } else {
                let (body, response) = try await URLSession.shared.data(from: release.url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw LabError("官方资源下载失败") }
                content = body
            }
            try Self.verify(content, release)
            let dest = file(lab, release)
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: dest, options: .atomic)
            if let old = files[lab.id], old != dest { try FileManager.default.removeItem(at: old) }
            files[lab.id] = dest
        } catch { notice = error.localizedDescription }
    }
    func uninstall(_ lab: Experiment) {
        guard !busy.contains(lab.id), let file = files[lab.id] else { return }
        do {
            try FileManager.default.removeItem(at: file)
            files[lab.id] = nil
        } catch { notice = error.localizedDescription }
    }
    func check(_ lab: Experiment) async {
        guard let latest = lab.latest, busy.insert(lab.id).inserted else { return }
        defer { busy.remove(lab.id) }
        do {
            let (data, response) = try await URLSession.shared.data(from: latest)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let head = String(data: data.prefix(2200), encoding: .utf8) ?? String(data: data.prefix(1900), encoding: .utf8),
                  let range = head.range(of: #"\d+\.\d+\.\d+"#, options: .regularExpression) else {
                throw LabError("无法识别上游版本")
            }
            notice = "官方最新版本 \(head[range])，清单版本 \(lab.version)。仅允许安装清单内已校验的版本。"
        } catch { notice = error.localizedDescription }
    }
}
