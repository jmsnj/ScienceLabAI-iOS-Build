import SwiftUI
import UniformTypeIdentifiers

private struct PluginDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(text: String) { data = Data(text.utf8) }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw LabError("无法读取实验文件") }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct PlayerView: View {
    let lab: Experiment
    @EnvironmentObject private var store: LabStore
    @Environment(\.horizontalSizeClass) private var size
    @StateObject private var runtime = Runtime()
    @StateObject private var chat = Assistant()
    @State private var panel = false
    @State private var notebook = false
    @State private var info = false
    @State private var importing = false
    @State private var exporting = false
    @State private var document: PluginDocument?
    @State private var filename = ""
    @State private var errorText = ""
    private var wide: Bool { UIDevice.current.userInterfaceIdiom == .pad && size == .regular }

    var body: some View {
        HStack(spacing: 8) {
            VStack(spacing: 0) {
                ZStack {
                    WebCanvas(runtime: runtime)
                    if runtime.loading { ProgressView().padding().background(.regularMaterial, in: Capsule()) }
                    if let problem = runtime.problem {
                        VStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle")
                            Text(problem).font(.callout)
                            Button("重新载入") { runtime.open(lab, store: store, retry: true) }
                        }.padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 12))
                HStack {
                    Link(lab.attribution, destination: lab.source)
                        .font(.caption2).foregroundColor(.secondary).multilineTextAlignment(.leading)
                    Spacer()
                    Button { info = true } label: { Image(systemName: "info.circle") }.accessibilityLabel("实验说明")
                    if !wide {
                        Button { panel = true } label: { Label("AI 助手", systemImage: "sparkles").fixedSize() }
                            .buttonStyle(.borderedProminent).controlSize(.small)
                    }
                }.padding(.vertical, 6)
            }
            if wide { assistant.frame(width: 318) }
        }.padding(.horizontal, 8)
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(lab.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if let mode = lab.studioMode { tools(mode) }
                Button { notebook = true } label: { Label("实验记录", systemImage: "book.closed") }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            transfer {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                guard let bytes = try handle.read(upToCount: 32_001), bytes.count <= 32_000,
                      let text = String(data: bytes, encoding: .utf8) else { throw LabError("请使用 32 KB 以内的 UTF-8 JSON 文件") }
                try await runtime.studio(.preview, [text])
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: filename) { result in
            if case let .failure(error) = result { errorText = error.localizedDescription }
        }
        .alert("实验工作台", isPresented: Binding(get: { !errorText.isEmpty }, set: { _ in errorText = "" })) {
            Button("好") {}
        } message: { Text(errorText) }
        .onAppear { runtime.open(lab, store: store) }
        .onDisappear { if !notebook && !panel { chat.cancel() } }
        .onChange(of: wide) { if $0 { panel = false } }
        .sheet(isPresented: $panel) {
            assistant.presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $notebook) { NotebookView(lab: lab, runtime: runtime) }
        .alert(lab.name, isPresented: $info) {
            Button("好") {}
        } message: { Text("\(lab.summary)\n\n\(lab.limits)\n\n\(lab.attribution) · \(store.version(lab))") }
    }
    private func transfer(_ action: @escaping @MainActor () async throws -> Void) {
        Task { do { try await action() } catch { errorText = error.localizedDescription } }
    }

    private func exportPlugin(snapshot: Bool) {
        transfer {
            document = PluginDocument(text: try await runtime.studio(.exportData, [snapshot]))
            filename = snapshot ? "argon-snapshot" : lab.id
            exporting = true
        }
    }

    private func tools(_ mode: String) -> some View {
        Menu {
            Button("AI 设计实验") {
                chat.design = true
                if !wide { panel = true }
            }.disabled(chat.busy)
            if mode != "molecule" {
                Button("引入其他实验的读数") {
                    transfer { try await runtime.studio(.receive, [store.exchange(excluding: lab)]) }
                }
            }
            Button("导入实验插件") { importing = true }
            Button("导出实验插件") { exportPlugin(snapshot: false) }
            if mode == "argon" { Button("导出三维快照") { exportPlugin(snapshot: true) } }
        } label: { Label("工作台工具", systemImage: "wrench.and.screwdriver") }
        .disabled(runtime.loading || runtime.problem != nil)
    }

    private var assistant: some View { ChatPanel(lab: lab, runtime: runtime, chat: chat, panel: $panel) }
}

extension Envelope: Identifiable { var id: String { profile.id.uuidString + question } }

@MainActor
final class Assistant: ObservableObject {
    @Published var design = false
    @Published var input = ""
    @Published var preview: Envelope?
    @Published var busy = false
    @Published var status = ""
    @Published var partial = ""
    private var running: Task<Void, Never>?
    func cancel() {
        running?.cancel()
        running = nil
        busy = false
        partial = ""
    }

    func prepare(_ lab: Experiment, store: LabStore, runtime: Runtime) {
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !busy else { return }
        let p = store.settings.current
        guard !p.model.isEmpty else { status = "请点击齿轮设置服务与模型。"; return }
        busy = true
        status = ""
        running = Task {
            defer { if !Task.isCancelled { busy = false } }
            do {
                let state = p.parameters ? await runtime.state() : nil
                let image = p.screenshot ? try await runtime.snapshot() : nil
                let refs = store.db?.search(question, tag: lab.tag) ?? []
                let context = try Envelope.context(lab: lab, version: store.version(lab), book: store.book(lab),
                                                   state: state, profile: p, references: refs)
                try Task.checkCancellation()
                preview = Envelope(question: question, context: context, photo: image, profile: p,
                                   draft: design ? lab.studioMode.flatMap(Envelope.blueprint) : nil)
            } catch { if !Task.isCancelled { status = error.localizedDescription } }
        }
    }

    func send(_ e: Envelope, lab: Experiment, store: LabStore) {
        preview = nil
        busy = true
        status = ""
        running = Task {
            defer { if !Task.isCancelled { busy = false; partial = "" } }
            do {
                let token = try Vault.read(e.profile)
                let reply = try await Gateway.ask(e, key: token) { text in
                    if !Task.isCancelled { self.partial = text }
                }
                try Task.checkCancellation()
                store.edit(lab) {
                    $0.messages.append(Message(mine: true,text: e.question))
                    $0.messages.append(Message(mine: false,text: reply))
                }
                input = ""
                design = false
            } catch { if !Task.isCancelled { status = error.localizedDescription } }
        }
    }
}

struct ChatPanel: View {
    let lab: Experiment
    @ObservedObject var runtime: Runtime
    @ObservedObject var chat: Assistant
    @Binding var panel: Bool
    @State private var invalid = ""
    @EnvironmentObject private var store: LabStore
    @State private var settings = false
    @State private var state: String?
    @State private var clear = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "sparkles").foregroundColor(.mint)
                Text("实验助手").font(.headline)
                Spacer()
                Button { settings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("AI 服务设置")
                Button { clear = true } label: { Image(systemName: "trash") }.accessibilityLabel("清除对话")
            }.padding(.top, 8)
            VStack(alignment: .leading, spacing: 6) {
                Text(lab.name + " · " + store.settings.current.name).font(.subheadline.bold())
                Text(state == nil ? "当前未读到参数。开启截图后可分析画面，无法确认内部数值。" : "可读取部分公开参数，未覆盖全部模型状态。")
                    .font(.caption).foregroundColor(.secondary)
                if let state, let result = Science.readout(for: lab.id, state: state) {
                    Text("本地复核 · " + result).font(.caption)
                }
                Button("刷新可读状态") { Task { state = await runtime.state() } }.font(.caption)
            }.frame(maxWidth: .infinity, alignment: .leading)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if store.book(lab).messages.isEmpty {
                            Text(lab.summary).font(.callout)
                            ForEach(["解释当前现象与模型限制","下一步如何验证？","根据已附记录生成实验报告"],id: \.self) { text in
                                Button(text) { chat.input = text }.buttonStyle(.bordered)
                            }
                        }
                        ForEach(store.book(lab).messages) { message in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(message.mine ? "我" : "AI 解答 · 请核实").font(.caption.bold()).foregroundColor(.secondary)
                                Text(verbatim: message.text).textSelection(.enabled)
                                if !message.mine && lab.studioMode != nil {
                                    Button("验证并预览实验草案") {
                                        Task {
                                            do {
                                                try await runtime.studio(.preview, [message.text])
                                                panel = false
                                            } catch { invalid = error.localizedDescription }
                                        }
                                    }.font(.footnote).disabled(runtime.loading || chat.busy)
                                }
                            }.padding(10).frame(maxWidth: .infinity,alignment: .leading)
                                .background(message.mine ? Color.teal.opacity(0.13) : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                        }
                        if !chat.partial.isEmpty { Text(verbatim: chat.partial) }
                        if !chat.status.isEmpty { Text(chat.status).foregroundColor(.orange).font(.footnote) }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                }
                .onAppear { scroll.scrollTo("bottom") }
                .onChange(of: store.book(lab).messages.count) { _ in scroll.scrollTo("bottom") }
                .onChange(of: chat.partial) { _ in scroll.scrollTo("bottom") }
            }
            if lab.studioMode != nil {
                Toggle("AI 设计实验 · 仅生成草案", isOn: $chat.design).font(.caption.bold()).disabled(chat.busy)
            }
            HStack {
                TextField(chat.design ? "描述要构建的实验和变量…" : "询问当前实验…", text: $chat.input, axis: .vertical).lineLimit(1...4)
                    .textFieldStyle(.roundedBorder).disabled(chat.busy)
                if chat.busy {
                    Button("停止") { chat.cancel() }
                } else {
                    Button("预览") { chat.prepare(lab, store: store, runtime: runtime) }.disabled(chat.input.isEmpty)
                }
            }
        }.padding(14).background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .task(id: runtime.loading) {
            if !runtime.loading {
                try? await Task.sleep(nanoseconds: 800_000_000)
                if !Task.isCancelled { state = await runtime.state() }
            }
        }
        .confirmationDialog("删除本实验的所有对话？", isPresented: $clear, titleVisibility: .visible) {
            Button("删除", role: .destructive) { chat.cancel(); store.edit(lab) { $0.messages = [] } }
        }
        .alert("无法预览草案", isPresented: Binding(get: { !invalid.isEmpty }, set: { _ in invalid = "" })) {
            Button("好") {}
        } message: { Text(invalid) }
        .sheet(isPresented: $settings) { SettingsView() }
        .sheet(item: $chat.preview) { e in
            NavigationStack {
                List {
                    Section("发送至") {
                        Text(e.profile.base)
                        Text(e.model)
                        if e.profile.tools { Text("允许一轮只读计算，结果回传同一服务。") }
                    }
                    Section("问题") { Text(verbatim: e.question) }
                    if let data = e.photo, let image = UIImage(data: data) {
                        Section("实验截图") { Image(uiImage: image).resizable().scaledToFit() }
                    }
                    Section("实验上下文") { Text(verbatim: e.context).font(.caption.monospaced()).textSelection(.enabled) }
                    if e.draft != nil { Text("本次将请求生成 JSON 实验草案，载入前还需在本机确认。") }
                    DisclosureGroup("系统提示") { Text(verbatim: e.instruction).font(.caption) }
                }.navigationTitle("确认本次请求").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("取消") { chat.preview = nil } }
                        ToolbarItem(placement: .confirmationAction) { Button("发送") { chat.send(e, lab: lab, store: store) } }
                    }
            }
        }
    }
}
