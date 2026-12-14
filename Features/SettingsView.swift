import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: LabStore
    @Environment(\.dismiss) private var dismiss
    @State private var config = Settings()
    @State private var key = ""
    @State private var models = [String]()
    @State private var status = ""
    @State private var testing = false
    @State private var loaded = false
    private var profile: Profile { config.current }

    var body: some View {
        NavigationStack {
            Form {
                Section("OpenAI Chat Completions 兼容协议") {
                    Picker("当前方案", selection: Binding(get: { config.index }, set: { i in
                        if save() { config.index = i; loadKey() }
                    })) {
                        ForEach(config.profiles.indices, id: \.self) { i in
                            Text(config.profiles[i].name).tag(i)
                        }
                    }
                    Button("新增方案") {
                        if save() {
                            config.profiles.append(Profile())
                            config.index = config.profiles.count - 1
                            loadKey()
                        }
                    }
                    TextField("方案名称", text: $config.profiles[config.index].name)
                    TextField("Base URL（包含 /v1）", text: $config.profiles[config.index].base)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: profile.base) { _ in loadKey() }
                    SecureField("API Key · 保存在钥匙串", text: $key)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Text("密钥按服务地址隔离。更换地址前可清空密钥并保存。仅向可信服务提交数据。")
                        .font(.footnote).foregroundColor(.secondary)
                }
                modelSettings
                Section("可附带的实验数据") {
                    Toggle("当前实验截图", isOn: $config.profiles[config.index].screenshot)
                    Toggle("可读参数、测量记录与笔记", isOn: $config.profiles[config.index].parameters)
                    Toggle("近期操作与对话", isOn: $config.profiles[config.index].history)
                    Text("每次发送前都可预览。远程服务可能保留内容。局域网无密钥服务可用 http://主机名.local:端口/v1。")
                        .font(.footnote).foregroundColor(.secondary)
                }
                Section("回答") {
                    HStack {
                        Text("Temperature")
                        Slider(value: $config.profiles[config.index].temperature, in: 0...1, step: 0.1)
                        Text(profile.temperature, format: .number.precision(.fractionLength(1)))
                    }
                    Stepper("最多 \(profile.limit) tokens", value: $config.profiles[config.index].limit, in: 400...8000, step: 400)
                    Stepper("超时 \(Int(profile.timeout)) 秒", value: $config.profiles[config.index].timeout, in: 15...180, step: 15)
                    Toggle("流式回答", isOn: $config.profiles[config.index].stream)
                    Toggle("允许只读科学计算", isOn: $config.profiles[config.index].tools)
                    Text("工具请求使用非流式，最多一轮。模型不能操作实验。").font(.caption)
                    TextField("自定义表达偏好", text: $config.profiles[config.index].preference, axis: .vertical)
                }
                if config.profiles.count > 1 {
                    Button("删除当前方案与对应密钥", role: .destructive) {
                        do {
                            try Vault.save("", for: profile)
                            config.profiles.remove(at: config.index)
                            config.index = 0
                            loadKey()
                            _ = save()
                        } catch { status = error.localizedDescription }
                    }
                }
            }
            .disabled(testing)
            .navigationTitle("AI 服务设置").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { if save() { dismiss() } }.disabled(testing) }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                config = store.settings
                loadKey()
            }
        }
    }

    private var modelSettings: some View {
        Section("模型与连接测试") {
            TextField("模型 ID", text: $config.profiles[config.index].model)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("视觉模型 ID（留空沿用主模型）", text: $config.profiles[config.index].visionModel)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            if !models.isEmpty {
                Menu("从列表选择主模型") {
                    ForEach(models, id: \.self) { id in Button(id) { config.profiles[config.index].model = id } }
                }
            }
            Button("获取模型列表") { test(list: true) }
            Button("测试当前配置（会产生 API 用量）") { test(list: false) }
            if testing { ProgressView() }
            if !status.isEmpty { Text(status).font(.footnote).textSelection(.enabled) }
        }
    }
    private func test(list: Bool) {
        testing = true
        status = ""
        Task {
            defer { testing = false }
            do {
                if list {
                    models = try await Gateway.models(profile, key: key)
                    status = "发现 \(models.count) 个模型"
                } else {
                    let image = profile.screenshot ? UIImage(systemName: "circle.fill")?.withTintColor(.blue).jpegData(compressionQuality: 0.8) : nil
                    let e = Envelope(question: image == nil ? "只回复 OK" : "描述测试图中的形状和颜色", context: "连接测试", photo: image, profile: profile)
                    let answer = try await Gateway.ask(e, key: key) { _ in }
                    status = "测试响应：" + String(answer.prefix(180))
                }
            } catch { status = error.localizedDescription }
        }
    }
    private func loadKey() {
        models = []
        key = ""
        status = ""
        do { key = try Vault.read(profile) } catch { status = error.localizedDescription }
    }
    private func save() -> Bool {
        do {
            _ = try profile.endpoint("models")
            try Vault.save(key, for: profile)
            try config.persist()
            store.settings = config
            return true
        } catch { status = error.localizedDescription; return false }
    }
}
