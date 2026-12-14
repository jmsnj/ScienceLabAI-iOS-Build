import SwiftUI
import Charts
import UniformTypeIdentifiers

struct NotebookView: View {
    let lab: Experiment
    let runtime: Runtime
    @EnvironmentObject private var store: LabStore
    @Environment(\.dismiss) private var dismiss
    @State private var quantity = ""
    @State private var unit = ""
    @State private var value = ""
    @State private var memo = ""
    @State private var notes = ""
    @State private var state = ""
    @State private var group = ""
    @State private var document: ExportFile?
    @State private var exporting = false
    @State private var fileType = UTType.json
    @State private var errorMessage = ""
    @State private var ready = false
    private var book: Notebook { store.book(lab) }
    private var series: [String] { Array(Set(book.samples.map(\.series))).sorted() }
    private var selection: String { series.contains(group) ? group : series.first ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section("实验笔记") {
                    Text(lab.summary)
                    TextEditor(text: $notes).frame(minHeight: 90)
                    Button("记录当前可读状态") {
                        Task {
                            if let sample = await runtime.state() {
                                let points = Science.capture(for: lab.id, state: sample)
                                if !points.isEmpty {
                                    store.edit(lab) { $0.samples.append(contentsOf: points) }
                                    group = points[0].series
                                }
                                state = points.isEmpty ? "已存入笔记" : "已存入笔记，并添加 \(points.count) 个数据点"
                                notes += "\n\(Date().formatted()) · 页面公开状态\n" + sample
                                persist()
                            } else { state = "当前仅支持画面理解，请手动记录仪表读数。" }
                        }
                    }
                    if !state.isEmpty { Text(state).font(.caption).textSelection(.enabled) }
                }
                Section("手动记录测量值") {
                    TextField("测量量，例如电压", text: $quantity)
                    HStack {
                        TextField("数值", text: $value).keyboardType(.numbersAndPunctuation)
                        TextField("单位，例如 V", text: $unit)
                    }
                    TextField("实验条件或备注", text: $memo)
                    Button("添加测量点") {
                        guard let x = Double(value), x.isFinite else { errorMessage = "请输入有效数值"; return }
                        let point = Sample(quantity: quantity, value: x, unit: unit, note: memo)
                        group = point.series
                        store.edit(lab) { $0.samples.append(point) }
                        value = ""
                        memo = ""
                    }.disabled(quantity.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || value.isEmpty)
                }
                if !series.isEmpty { chartSection }
                CalculatorSection()
                Section("原理与适用范围") {
                    Text(lab.limits)
                    ForEach(store.db?.search("", tag: lab.tag) ?? [], id: \.self) { ref in
                        Text(ref.text)
                        if let link = URL(string: ref.link) { Link(ref.title, destination: link) }
                    }
                }
                Section("导出到文件") {
                    Button("CSV · 测量数据") { export(.commaSeparatedText) }
                    Button("JSON · 记录、操作与对话") { export(.json) }
                    Button("PDF · 实验报告") { export(.pdf) }
                    Button("TXT · AI 对话") { export(.plainText) }
                }
            }.navigationTitle("实验记录").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { persist(); dismiss() } } }
                .onAppear { if !ready { notes = book.notes; ready = true } }
                .onDisappear { persist() }
                .fileExporter(isPresented: $exporting, document: document, contentType: fileType,
                              defaultFilename: lab.id + "-report") { result in
                    if case .failure(let error) = result { errorMessage = error.localizedDescription }
                }
                .alert("记录提示", isPresented: Binding(get: { !errorMessage.isEmpty }, set: { _ in errorMessage = "" })) {
                    Button("好") {}
                } message: { Text(errorMessage) }
        }
    }
    private var chartSection: some View {
        Section("测量曲线 · 横轴为记录时间") {
            Picker("数据系列", selection: Binding(get: { selection }, set: { group = $0 })) {
                ForEach(series, id: \.self) { Text($0).tag($0) }
            }
            Chart(book.samples.filter { $0.series == selection }) { point in
                LineMark(x: .value("时间", point.date), y: .value("数值", point.value))
                PointMark(x: .value("时间", point.date), y: .value("数值", point.value))
            }.frame(height: 170)
            ForEach(Science.statistics(book.samples), id: \.self) { Text($0).font(.footnote) }
            ForEach(book.samples) { sample in
                VStack(alignment: .leading) {
                    Text("\(sample.quantity)  \(sample.value.formatted()) \(sample.unit)")
                    Text(sample.date.formatted() + "  " + sample.note).font(.caption).foregroundColor(.secondary)
                }
            }.onDelete { indices in store.edit(lab) { $0.samples.remove(atOffsets: indices) } }
        }
    }
    private func persist() {
        if ready && book.notes != notes { store.edit(lab) { $0.notes = notes } }
    }
    private func export(_ type: UTType) {
        persist()
        do {
            let data: Data
            if type == .pdf {
                let measurements = book.samples.map { "\($0.date.formatted())   \($0.quantity)   \($0.value) \($0.unit)   \($0.note)" }
                let body: String = ["ScienceLab AI    /    实验报告",lab.name + " · " + store.version(lab), lab.summary,
                            "实验笔记",notes,"测量记录（含仿真与手动记录）",measurements.joined(separator: "\n"),
                            "数据统计",Science.statistics(book.samples).joined(separator: "\n"),
                            "模型限制",lab.limits,"来源",lab.attribution,lab.source.absoluteString].joined(separator: "\n\n")
                data = ExportFile.pdf(body)
            } else if type == .json {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted,.sortedKeys]
                encoder.dateEncodingStrategy = .iso8601
                data = try encoder.encode(Report(experiment: lab, activeVersion: store.version(lab), notebook: book))
            } else if type == .plainText {
                data = Data(book.messages.map { ($0.mine ? "我\n" : "AI\n") + $0.text }.joined(separator: "\n\n").utf8)
            } else { data = Data(("\u{feff}" + book.csv).utf8) }
            document = ExportFile(data: data)
            fileType = type
            exporting = true
        } catch { errorMessage = error.localizedDescription }
    }
}

private struct Report: Encodable {
    let experiment: Experiment
    let activeVersion: String
    let notebook: Notebook
}

private struct ExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json,.commaSeparatedText,.plainText,.pdf] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }

    static func pdf(_ text: String) -> Data {
        let attributed = NSMutableAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: UIColor.black])
        attributed.addAttribute(.font, value: UIFont.boldSystemFont(ofSize: 21), range: (text as NSString).lineRange(for: NSRange(location: 0,length: 0)))
        let storage = NSTextStorage(attributedString: attributed)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        return UIGraphicsPDFRenderer(bounds: CGRect(x: 0,y: 0,width: 595,height: 842)).pdfData { context in
            var used = 0
            while used < layout.numberOfGlyphs {
                let container = NSTextContainer(size: CGSize(width: 505,height: 740))
                layout.addTextContainer(container)
                let range = layout.glyphRange(for: container)
                guard range.length > 0 else { break }
                context.beginPage()
                layout.drawGlyphs(forGlyphRange: range, at: CGPoint(x: 45,y: 48))
                used = NSMaxRange(range)
            }
        }
    }
}

private struct CalculatorSection: View {
    private struct Operation: Identifiable {
        let id, name, first, second: String
        init(_ id: String, _ name: String, _ first: String, _ second: String = "") {
            self.id = id; self.name = name; self.first = first; self.second = second
        }
    }
    private let choices = [
        Operation("ohm", "欧姆定律", "电压 (V)", "电阻 (Ω)"),
        Operation("period", "小角度单摆", "摆长 (m)", "重力加速度 (m/s²)"),
        Operation("ph", "一元强酸 pH 近似", "浓度 (mol/L)"),
        Operation("molarity", "物质的量浓度", "已溶物质的量 (mol)", "溶液体积 (L)"),
        Operation("kelvin", "温度转换", "摄氏温度 (°C)")
    ]
    @State private var index = 0
    @State private var first = ""
    @State private var second = ""
    private var op: Operation { choices[index] }
    private var output: String {
        guard let x = Double(first), let y = Double(op.second.isEmpty ? "0" : second) else { return "填写参数后自动计算。" }
        do { return try Science.compute(op.id, x: x, y: y) }
        catch { return error.localizedDescription }
    }
    var body: some View {
        Section("本地计算") {
            DisclosureGroup("科学计算器") {
                Picker("公式", selection: $index) {
                    ForEach(choices.indices, id: \.self) { i in Text(choices[i].name).tag(i) }
                }.onChange(of: index) { _ in first = ""; second = "" }
                TextField(op.first, text: $first).keyboardType(.numbersAndPunctuation)
                if !op.second.isEmpty { TextField(op.second, text: $second).keyboardType(.numbersAndPunctuation) }
                Text(output).font(.footnote).textSelection(.enabled)
            }
        }
    }
}
