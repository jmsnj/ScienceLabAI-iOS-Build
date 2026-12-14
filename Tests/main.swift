import Foundation

func load<T: Decodable>(_ path: String) throws -> T {
    try JSONDecoder().decode(T.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
}

let refs: [Reference] = try load("LabContent/Knowledge/library.json")
let db = try Database(path: ":memory:", references: refs)
let names = try FileManager.default.contentsOfDirectory(atPath: "LabContent/Manifests").filter { $0.hasSuffix(".json") }
let catalog: [Experiment] = try names.map { try load("LabContent/Manifests/" + $0) }
precondition(catalog.count == 24 && Set(catalog.map(\.id)).count == catalog.count)
precondition(catalog.filter(\.bundled).count == 7)
for lab in catalog {
    let hits = db.search("pH 和电阻", tag: lab.tag)
    precondition(hits.first?.tag == lab.tag)
    if lab.provider == "PhET" { precondition(lab.sha256?.count == 64 && lab.previous?.sha256.count == 64) }
}
let acid = catalog.first { $0.id == "acid-base-solutions" }!
precondition(db.search("电流和电阻", tag: acid.tag).contains { $0.tag == "电阻" })
var book = Notebook()
book.messages.append(Message(mine: true, text: "PRIVATE_CHAT"))
book.notes = "PRIVATE_NOTE"
book.actions = ["PRIVATE_ACTION"]
book.samples = [Sample(quantity: "U",value: 1,unit: "V",note: "=SUM(B2)"),
                Sample(quantity: "U",value: 3,unit: "V",note: "PRIVATE_SAMPLE")]
try db.save(book, id: acid.id)
let restored = try db.load(acid.id)
let isolated = try db.load("ohms-law")
precondition(restored.samples.count == 2 && isolated.samples.isEmpty)
precondition(Science.statistics(restored.samples)[0].contains("均值 2"))
precondition(restored.csv.contains("'=SUM"))
let state = #"{"source":"DOM","controls":[{"value":"500 Ohms"},{"value":"4.5 Volts"}]}"#
precondition(Science.readout(for: "ohms-law", state: state)?.hasSuffix("0.009") == true)
precondition(Science.readout(for: "ohms-law", state: "{}") == nil)
precondition(Science.readout(for: "other", state: state) == nil)
let ph = try Science.compute("ph", x: 0.01, y: 0)
precondition(ph.hasSuffix("→ 2"))
precondition((try? Science.compute("ph", x: 0, y: 1)) == nil)
precondition((try? Science.compute("ohm", x: 10, y: 0)) == nil)
precondition(Tool.run(["name":"reset"]) == "工具或参数无效")
precondition(Tool.run(["name":"science","arguments":#"{"kind":"kelvin","x":0}"#]).hasSuffix("273.15"))
for mask in 0...7 {
    var p = Profile()
    p.history = mask & 1 != 0
    p.parameters = mask & 2 != 0
    p.screenshot = mask & 4 != 0
    let ctx = try Envelope.context(lab: acid, version: acid.version, book: book,
                                   state: state, profile: p, references: refs)
    for text in ["PRIVATE_CHAT","PRIVATE_ACTION"] { precondition(ctx.contains(text) == p.history) }
    for text in ["PRIVATE_SAMPLE","PRIVATE_NOTE","4.5 Volts"] { precondition(ctx.contains(text) == p.parameters) }
}
var profile = Profile()
let endpoint = try profile.endpoint("chat/completions")
precondition(endpoint.absoluteString == "https://api.openai.com/v1/chat/completions")
for unsafe in ["http://example.com/v1","https://name:pass@example.com","https://example.com?key=test","file:///tmp"] {
    profile.base = unsafe
    precondition((try? profile.endpoint("models")) == nil)
}
print("PASS · 24 manifests, SQLite + FTS5, experiment isolation, CSV, reference calculations, tool allowlist, consent combinations, endpoint policy")
let points = Science.capture(for:"ohms-law", state:state)
precondition(points.count == 3 && points.last?.value == 0.009)
precondition(Science.capture(for:"other", state:state).isEmpty)
let pendulum = #"{"source":"myPhysicsLab","values":{"ANGLE":1.0,"ANGLE_VELOCITY":2.0,"TOTAL_ENERGY":4.505}}"#
precondition(Science.capture(for:"myphysicslab", state:pendulum).count == 3)
precondition(Set(catalog.compactMap(\.studioMode)) == Set(Experiment.modes))
for mode in Experiment.modes {
    let json = """
    {"mode":"\(mode)","source":"ScienceLab","name":"示例","measurements":[{"quantity":"长度","unit":"Å","value":1.2}]}
    """
    precondition(Science.capture(for:"studio-"+mode, state:json).first?.value == 1.2)
    precondition(Science.capture(for:"studio-"+mode, state:json.replacingOccurrences(of:"ScienceLab",with:"DOM")).isEmpty)
    precondition(Science.capture(for:"studio-other", state:json).isEmpty)
    let prompt = Envelope.blueprint(mode)!
    let example = prompt.split(separator:"\n").first { $0.hasPrefix("{") }!
    let draft = try JSONSerialization.jsonObject(with: Data(example.utf8)) as! [String:Any]
    precondition(draft["kind"] as? String == mode)
}
precondition(Envelope.blueprint("pdom") == nil)
print("PASS · automatic measurement series, studio isolation and AI draft formats")
