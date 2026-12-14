import Foundation
import Security

enum Vault {
    private static func query(_ profile: Profile) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "ScienceLabAI.APIKey",
         kSecAttrAccount as String: profile.account]
    }
    static func save(_ key: String, for profile: Profile) throws {
        var q = query(profile)
        if key.isEmpty {
            let status = SecItemDelete(q as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw LabError("无法删除密钥") }
            return
        }
        let attrs: [String: Any] = [kSecValueData as String: Data(key.utf8),
                                   kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            q.merge(attrs) { _, value in value }
            status = SecItemAdd(q as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw LabError("无法保存到钥匙串") }
    }
    static func read(_ profile: Profile) throws -> String {
        var q = query(profile)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = result as? Data else { throw LabError("无法读取钥匙串") }
        return String(decoding: data, as: UTF8.self)
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Gateway {
    typealias Object = [String: Any]
    static let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)

    private static func request(_ profile: Profile, path: String, key: String) throws -> URLRequest {
        var r = URLRequest(url: try profile.endpoint(path), timeoutInterval: profile.timeout)
        if !key.isEmpty {
            guard r.url?.scheme == "https" else { throw LabError("带密钥请求必须使用 HTTPS") }
            r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return r
    }

    private static func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw LabError("服务返回 HTTP \(code)。请检查地址、密钥、额度及模型对图片、工具和流式输出的支持。")
        }
    }
    static func models(_ p: Profile, key: String) async throws -> [String] {
        let (data, response) = try await session.data(for: request(p, path: "models", key: key))
        try check(response)
        let object = try JSONSerialization.jsonObject(with: data) as? Object
        guard let rows = object?["data"] as? [Object] else { throw LabError("未返回兼容的模型列表") }
        return rows.compactMap { $0["id"] as? String }.sorted()
    }

    static func ask(_ e: Envelope, key: String, progress: @escaping (String) async -> Void) async throws -> String {
        let p = e.profile
        guard !e.model.isEmpty else { throw LabError("请先在 AI 设置中填写模型 ID") }
        let text = "上下文数据\n\(e.context)\n\n用户问题\n\(e.question)"
        var user: Object = ["role":"user","content":text]
        if let data = e.photo {
            let url = "data:image/jpeg;base64," + data.base64EncodedString()
            let parts: [Object] = [["type":"text","text":text],["type":"image_url","image_url":["url":url]]]
            user["content"] = parts
        }
        var messages: [Object] = [["role":"system","content":e.instruction],user]
        for round in 0...1 {
            let useTools = round == 0 && p.tools
            let streaming = p.stream && !useTools
            var body: Object = ["model":e.model, "messages":messages, "temperature":p.temperature,
                                "max_tokens":p.limit, "stream":streaming]
            if useTools { body["tools"] = [Tool.schema] }
            var r = try request(p, path: "chat/completions", key: key)
            r.httpMethod = "POST"
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            if streaming {
                let (bytes, response) = try await session.bytes(for: r)
                try check(response)
                var answer = ""
                for try await line in bytes.lines {
                    try Task.checkCancellation()
                    guard line.hasPrefix("data:") else { continue }
                    let chunk = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if chunk == "[DONE]" { break }
                    guard let obj = try JSONSerialization.jsonObject(with: Data(chunk.utf8)) as? Object,
                          obj["error"] == nil else { throw LabError("流式服务异常") }
                    if let delta = (obj["choices"] as? [Object])?.first?["delta"] as? Object,
                       let token = delta["content"] as? String {
                        answer += token
                        await progress(answer)
                    }
                }
                if !answer.isEmpty { return answer }
                throw LabError("没有收到回答，请检查模型是否支持流式输出")
            }
            let (data, response) = try await session.data(for: r)
            try check(response)
            let obj = try JSONSerialization.jsonObject(with: data) as? Object
            guard let msg = (obj?["choices"] as? [Object])?.first?["message"] as? Object else {
                throw LabError("无法识别模型响应")
            }
            if useTools, let calls = msg["tool_calls"] as? [Object], !calls.isEmpty {
                guard calls.count <= 6 else { throw LabError("工具调用过多") }
                messages.append(msg)
                for call in calls {
                    guard let id = call["id"] as? String, let fn = call["function"] as? Object else {
                        throw LabError("无法识别工具请求")
                    }
                    messages.append(["role":"tool","tool_call_id":id,"content":Tool.run(fn)])
                }
                continue
            }
            if let answer = msg["content"] as? String, !answer.isEmpty { return answer }
            break
        }
        throw LabError("模型未返回文本回答")
    }
}
