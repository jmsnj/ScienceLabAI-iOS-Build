import SwiftUI
import UniformTypeIdentifiers

@main
struct ScienceLabApp: App {
    @StateObject private var store = LabStore()
    var body: some Scene {
        WindowGroup {
            LibraryView().environmentObject(store).tint(Color(red: 0.09, green: 0.48, blue: 0.55))
        }
    }
}

extension Experiment {
    var symbol: String {
        if let mode = studioMode {
            return ["chemistry":"testtube.2","model":"function","molecule":"atom","argon":"cube.transparent"][mode] ?? "atom"
        }
        switch category {
        case "化学": return "flask.fill"
        case "电学": return "bolt.fill"
        case "力学": return "gyroscope"
        case "热学": return "thermometer.medium"
        case "光学": return "sun.max.fill"
        default: return "waveform.path"
        }
    }
    var tint: Color {
        switch category {
        case "化学": return .teal
        case "电学": return .orange
        case "光学": return .indigo
        case "热学": return .pink
        default: return .blue
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject private var store: LabStore
    @State private var query = ""
    @State private var filter = "全部"
    @State private var settings = false
    @State private var installing: Experiment?
    @State private var importItem: Experiment?
    @State private var importing = false
    @State private var path = [Experiment]()
    private let options = ["全部","工作台","已离线","收藏","最近","化学","电学","力学","光学","热学","波动"]

    private var filtered: [Experiment] {
        var list = store.catalog.filter { lab in
            let match = query.isEmpty || [lab.name,lab.provider,lab.tag,lab.summary,lab.category].joined().localizedCaseInsensitiveContains(query)
            if !match { return false }
            switch filter {
            case "全部": return true
            case "工作台": return lab.studioMode != nil
            case "已离线": return lab.offline && store.ready(lab)
            case "收藏": return store.book(lab).favorite
            case "最近": return store.book(lab).opened != nil
            default: return filter == lab.category
            }
        }
        if filter == "最近" { list.sort { (store.book($0).opened ?? .distantPast) > (store.book($1).opened ?? .distantPast) } }
        return list
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if query.isEmpty && filter == "全部" { featured }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(options, id: \.self) { item in
                                Button(item) { filter = item }
                                    .buttonStyle(.borderedProminent)
                                    .tint(item == filter ? Color.accentColor : Color(uiColor: .secondarySystemGroupedBackground))
                                    .foregroundColor(item == filter ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    Text("\(filtered.count) 项实验").font(.subheadline.bold()).foregroundColor(.secondary)
                    if filtered.isEmpty { Text("没有匹配的实验").foregroundColor(.secondary) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300),spacing: 14)], spacing: 14) {
                        ForEach(filtered) { lab in card(lab) }
                    }
                }.padding()
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("实验库")
            .searchable(text: $query, prompt: "搜索主题、实验或平台")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { settings = true } label: { Label("AI 设置", systemImage: "gearshape") }
                }
            }
            .navigationDestination(for: Experiment.self) { lab in
                PlayerView(lab: lab).id(lab.id)
            }
        }
        .sheet(isPresented: $settings) { SettingsView() }
        .confirmationDialog("下载官方中文 HTML，校验通过后即可离线运行。", isPresented: Binding(
            get: { installing != nil }, set: { if !$0 { installing = nil } }
        ), titleVisibility: .visible, presenting: installing) { lab in
            if let release = store.releases(lab).first {
                Button("下载 \(lab.name) · \(release.version)") { Task { await store.install(lab, release: release) } }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.html]) { result in
            guard let lab = importItem, let v = store.releases(lab).first else { return }
            do {
                let url = try result.get()
                Task { await store.install(lab, release: v, imported: url) }
            } catch { store.notice = error.localizedDescription }
        }
        .alert("ScienceLab AI", isPresented: Binding(get: { store.notice != nil }, set: { _ in store.notice = nil })) {
            Button("好") { store.notice = nil }
        } message: { Text(store.notice ?? "") }
    }

    @ViewBuilder private var featured: some View {
        let recent = store.catalog.filter { store.ready($0) && store.book($0).opened != nil }
            .max { (store.book($0).opened ?? .distantPast) < (store.book($1).opened ?? .distantPast) }
        if let lab = recent ?? store.catalog.first {
            Button { path.append(lab) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(recent == nil ? "SCIENCELAB AI   /   从这里开始" : "SCIENCELAB AI   /   最近使用").font(.caption.bold()).foregroundColor(.mint)
                        Text(lab.name).font(.title.bold())
                        Text(lab.summary).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        Label("进入实验", systemImage: "arrow.right.circle.fill").font(.subheadline.bold()).padding(.top, 6)
                    }
                    Spacer()
                    Image(systemName: lab.symbol).font(.system(size: 56)).foregroundColor(.mint.opacity(0.85)).accessibilityHidden(true)
                }.multilineTextAlignment(.leading).foregroundColor(.white).padding(22)
                    .background(LinearGradient(colors: [Color(red: 0.07, green: 0.13, blue: 0.23),Color(red: 0.1, green: 0.32, blue: 0.4)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .clipShape(RoundedRectangle(cornerRadius: 22))
            }.buttonStyle(.plain)
        }
    }

    private func card(_ lab: Experiment) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: lab.symbol).font(.title3).foregroundColor(lab.tint).frame(width: 38,height: 38)
                    .background(lab.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading) {
                    Text(lab.name).font(.headline)
                    Text("\(lab.provider) · \(lab.category)").font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Button { store.edit(lab) { $0.favorite.toggle() } } label: {
                    Image(systemName: store.book(lab).favorite ? "star.fill" : "star")
                }.accessibilityLabel("切换收藏")
                resourceMenu(lab)
            }
            Text(lab.summary).font(.subheadline).foregroundColor(.secondary).lineLimit(2, reservesSpace: true)
            HStack {
                Text(lab.bundled ? "内置 · \(lab.version)" : !lab.offline ? "需联网" :
                        store.ready(lab) ? "已离线 · \(store.version(lab))" : "可下载 · \(lab.version)")
                    .font(.caption).foregroundColor(.secondary)
                Spacer()
                if store.busy.contains(lab.id) { ProgressView() }
                else {
                    Button(store.ready(lab) ? "打开" : "下载") {
                        if store.ready(lab) { path.append(lab) } else { installing = lab }
                    }.buttonStyle(.bordered)
                }
            }
        }.padding().background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func resourceMenu(_ lab: Experiment) -> some View {
        Menu {
            Link(lab.studioMode == nil ? "原始来源" : "参考资料", destination: lab.source)
            Button("关于模型与许可") { store.notice = "\(lab.attribution)\n\(lab.limits)\n\(lab.sha256 ?? "在线内容由原站更新")" }
            if lab.offline && lab.studioMode == nil {
                Button("检查上游版本") { Task { await store.check(lab) } }
                if !lab.bundled {
                    ForEach(store.releases(lab), id: \.version) { release in
                        Button("安装版本 \(release.version)") { Task { await store.install(lab, release: release) } }
                    }
                    Button("导入官方 HTML · \(lab.version)") { importItem = lab; importing = true }
                    if store.ready(lab) { Button("移除离线文件", role: .destructive) { store.uninstall(lab) } }
                }
            }
        } label: { Image(systemName: "ellipsis.circle").frame(width: 30,height: 36) }
        .disabled(store.busy.contains(lab.id)).accessibilityLabel("资源管理")
    }
}
