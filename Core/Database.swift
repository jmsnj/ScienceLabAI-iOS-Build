import Foundation
import SQLite3

final class Database {
    private var db: OpaquePointer?
    private let references: [Reference]

    init(path: String, references: [Reference]) throws {
        self.references = references
        guard sqlite3_open(path, &db) == SQLITE_OK else { throw LabError("无法打开本地数据库") }
        try query("CREATE TABLE IF NOT EXISTS notebooks (id TEXT PRIMARY KEY, data TEXT NOT NULL)")
        try query("CREATE VIRTUAL TABLE IF NOT EXISTS science USING fts5(terms)")
        try query("BEGIN")
        do {
            try query("DELETE FROM science")
            for (i, ref) in references.enumerated() {
                try query("INSERT INTO science(rowid, terms) VALUES(?,?)", [String(i+1), ref.tag+" "+ref.keywords])
            }
            try query("COMMIT")
        } catch { _ = try? query("ROLLBACK"); throw error }
    }

    deinit { sqlite3_close(db) }

    @discardableResult private func query(_ sql: String, _ args: [String] = []) throws -> [String] {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { throw LabError("数据库准备失败") }
        defer { sqlite3_finalize(s) }
        for (i, arg) in args.enumerated() {
            guard sqlite3_bind_text(s, Int32(i + 1), arg, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK else {
                throw LabError("写入数据失败")
            }
        }
        var results = [String]()
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW:
                if let p = sqlite3_column_text(s, 0) { results.append(String(cString: p)) }
            case SQLITE_DONE: return results
            default: throw LabError("读写本地记录失败")
            }
        }
    }

    func load(_ id: String) throws -> Notebook {
        guard let json = try query("SELECT data FROM notebooks WHERE id=?", [id]).first else { return Notebook() }
        return try JSONDecoder().decode(Notebook.self, from: Data(json.utf8))
    }

    func save(_ book: Notebook, id: String) throws {
        let data = try JSONEncoder().encode(book)
        try query("INSERT OR REPLACE INTO notebooks VALUES(?,?)", [id, String(decoding: data, as: UTF8.self)])
    }

    func search(_ question: String, tag: String) -> [Reference] {
        let all = references.flatMap { [$0.tag] + $0.keywords.components(separatedBy: " ") }
        let terms = Set(all.filter { !$0.isEmpty && ($0 == tag || question.localizedCaseInsensitiveContains($0)) })
        let search = terms.sorted().map { "\"\($0)\"" }.joined(separator: " OR ")
        let matches = (try? query("SELECT rowid FROM science WHERE science MATCH ? ORDER BY rank LIMIT 3", [search])) ?? []
        let indices = matches.compactMap(Int.init).map { $0 - 1 }.filter { references.indices.contains($0) }
        return Array((references.filter { $0.tag == tag } + indices.map { references[$0] }.filter { $0.tag != tag }).prefix(3))
    }
}
