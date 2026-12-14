import Foundation

struct Release: Codable, Hashable { let version, sha256: String; let url: URL }

struct Experiment: Codable, Identifiable, Hashable {
    let id, name, category, summary, limits, tag, provider, version, license, locale, adapter: String
    let url, source: URL
    let latest: URL?
    let previous: Release?
    let sha256: String?
    let bundled, offline: Bool
    let order: Int
    static let modes = ["chemistry", "model", "molecule", "argon"]
    var studioMode: String? {
        guard adapter == "studio", bundled, offline else { return nil }
        return Self.modes.first { id == "studio-" + $0 }
    }
    var attribution: String {
        provider == "PhET" ? "Simulation by PhET Interactive Simulations, University of Colorado Boulder · \(license)" : "\(provider) · \(license)"
    }
}

struct Message: Codable, Identifiable {
    var id = UUID()
    let mine: Bool
    let text: String
    var time = Date()
}

struct Sample: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let quantity: String
    let value: Double
    let unit: String
    let note: String
    var series: String { "\(quantity) (\(unit))" }
}

struct Notebook: Codable {
    var favorite = false
    var opened: Date?
    var samples = [Sample]()
    var messages = [Message]()
    var notes = ""
    var actions = [String]()
    var csv: String {
        func quote(_ s: String) -> String {
            let escaped = s.replacingOccurrences(of: "\"", with: "\"\"")
            let dangerous = s.trimmingCharacters(in: .whitespacesAndNewlines).first.map { "=+-@".contains($0) } ?? false
            return "\"" + (dangerous ? "'" : "") + escaped + "\""
        }
        let rows = samples.map {
            [ISO8601DateFormatter().string(from: $0.date), quote($0.quantity), String($0.value),
             quote($0.unit), quote($0.note)].joined(separator: ",")
        }
        return (["时间,测量量,数值,单位,备注"] + rows).joined(separator: "\r\n")
    }
}

struct Reference: Codable, Hashable {
    let tag, keywords, text, title, link: String
    var citation: String { "\(title) · \(text) \(link)" }
}

struct LabError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Science {
    static func statistics(_ samples: [Sample]) -> [String] {
        Dictionary(grouping: samples, by: \.series).sorted { $0.key < $1.key }.map { name, points in
            let numbers = points.map(\.value)
            let mean = numbers.reduce(0) { $0 + $1 / Double(numbers.count) }
            return "\(name) · n=\(numbers.count) · 均值 \(mean.formatted()) · 范围 \(numbers.min() ?? 0) – \(numbers.max() ?? 0)"
        }
    }

    static func compute(_ kind: String, x: Double, y: Double) throws -> String {
        guard x.isFinite, y.isFinite else { throw LabError("参数必须是有限数值") }
        let answer: Double
        let expression: String
        switch kind {
        case "ohm" where y > 0:
            answer = x / y
            expression = "理想欧姆元件 I = U/R，单位 A"
        case "ph" where x >= 1e-6 && x <= 0.1:
            answer = -log10(x)
            expression = "一元强酸完全解离，忽略水自解离及活度修正，pH ≈ −log₁₀(c / 1 mol·L⁻¹)"
        case "period" where x > 0 && y > 0:
            answer = 2 * Double.pi * sqrt(x / y)
            expression = "小角度、无阻尼单摆 T = 2π√(L/g)，单位 s"
        case "kelvin" where x >= -273.15:
            answer = x + 273.15
            expression = "摄氏温度换算为 K"
        case "molarity" where x >= 0 && y > 0:
            answer = x / y
            expression = "已溶物质的量 / 溶液体积，单位 mol/L"
        default: throw LabError("参数超出适用范围。电阻、体积、摆长和重力加速度必须为正，强酸近似限定 10⁻⁶ 至 0.1 mol/L。")
        }
        guard answer.isFinite else { throw LabError("计算溢出") }
        return "\(expression) → " + String(format: "%.8g", answer)
    }

    static func readout(for id: String, state: String) -> String? {
        guard let (u,r) = ohmValues(for: id, state: state) else { return nil }
        return try? compute("ohm", x: u, y: r)
    }

    static func capture(for id: String, state: String) -> [Sample] {
        if id.hasPrefix("studio-") {
            struct Reading: Decodable { let quantity, unit: String; let value: Double }
            struct State: Decodable { let source, mode, name: String; let measurements: [Reading] }
            guard let s = try? JSONDecoder().decode(State.self, from: Data(state.utf8)),
                  s.source == "ScienceLab", Experiment.modes.contains(s.mode), id == "studio-" + s.mode,
                  s.measurements.count <= 10, s.name.count <= 48,
                  s.measurements.allSatisfy({ $0.value.isFinite && !$0.quantity.isEmpty && $0.quantity.count <= 48 && $0.unit.count <= 16 })
            else { return [] }
            return s.measurements.map { Sample(quantity: $0.quantity, value: $0.value, unit: $0.unit, note: "仿真 · " + s.name) }
        }
        if let (u,r) = ohmValues(for: id, state: state) {
            return [Sample(quantity: "电压", value: u, unit: "V", note: "PhET 公开控件"),
                    Sample(quantity: "电阻", value: r, unit: "Ω", note: "PhET 公开控件"),
                    Sample(quantity: "理论电流", value: u / r, unit: "A", note: "由 U/R 计算")]
        }
        if id == "myphysicslab",
           let object = try? JSONSerialization.jsonObject(with: Data(state.utf8)) as? [String:Any],
           object["source"] as? String == "myPhysicsLab",
           let vars = object["values"] as? [String:Double] {
            let rows = [("ANGLE","摆角","rad"),("ANGLE_VELOCITY","角速度","rad/s"),("TOTAL_ENERGY","总能量","J")]
            return rows.compactMap { key, name, unit in
                guard let v = vars[key], v.isFinite else { return nil }
                return Sample(quantity: name,value: v,unit: unit,note: "myPhysicsLab 仿真")
            }
        }
        return []
    }

    private static func ohmValues(for id: String, state: String) -> (Double,Double)? {
        guard id == "ohms-law",
              let object = try? JSONSerialization.jsonObject(with: Data(state.utf8)) as? [String: Any],
              object["source"] as? String == "DOM",
              let fields = object["controls"] as? [[String: String]] else { return nil }
        func value(_ units: [String]) -> Double? {
            let matches = fields.compactMap { field -> Double? in
                let parts = (field["value"] ?? "").split(separator: " ")
                guard parts.count == 2, units.contains(parts[1].lowercased()) else { return nil }
                return Double(parts[0])
            }
            return matches.count == 1 ? matches[0] : nil
        }
        guard let u = value(["volts","volt","v","伏特"]), let r = value(["ohms","ohm","ω","欧姆"]), r > 0, (u/r).isFinite else { return nil }
        return (u,r)
    }
}
