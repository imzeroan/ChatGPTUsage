import Foundation

/// 通过 stdin/stdout 与本机 Codex App Server 通信。
/// 该客户端只使用本机已有登录态，不读取或管理 ChatGPT 凭据。
@MainActor
public final class CodexAppServerClient {
    public let executableURL: URL

    /// App Server 推送额度更新时调用；调用方可选择立即重新拉取完整快照。
    public var onRateLimitsUpdated: (@MainActor () -> Void)?

    private var process: Process?
    private var standardInput: FileHandle?
    private var standardOutput: FileHandle?
    private var outputBuffer = Data()
    private var nextRequestID = 1
    private var pendingRequests: [Int: CheckedContinuation<Data, Error>] = [:]
    private var timeoutTasks: [Int: Task<Void, Never>] = [:]
    private var initialized = false

    public init(executableURL: URL) {
        self.executableURL = executableURL
    }

    public func fetchRateLimits() async throws -> RateLimitsResponse {
        try await ensureConnected()
        let requestID = reserveRequestID()
        let message = try encode(
            JSONRPCRequest<EmptyParams>(
                id: requestID,
                method: "account/rateLimits/read",
                params: nil
            )
        )
        let data = try await submit(id: requestID, message: message)

        do {
            return try JSONDecoder().decode(RateLimitsResponse.self, from: data)
        } catch {
            throw UsageProviderError.protocolMismatch
        }
    }

    public func stop() {
        standardOutput?.readabilityHandler = nil
        standardInput?.closeFile()
        if process?.isRunning == true {
            process?.terminate()
        }
        clearConnection(resumingPendingWith: UsageProviderError.unavailable("本机 Codex 服务已停止。"))
    }

    private func ensureConnected() async throws {
        if process?.isRunning == true, initialized {
            return
        }

        clearConnection(resumingPendingWith: UsageProviderError.launchFailed)

        let inputPipe = Pipe()
        let outputPipe = Pipe()
        let newProcess = Process()
        newProcess.executableURL = executableURL
        newProcess.arguments = [
            "app-server",
            "--stdio",
            "-c",
            "analytics.enabled=false",
        ]
        newProcess.standardInput = inputPipe
        newProcess.standardOutput = outputPipe
        // 不继承或收集 stderr，避免将认证相关错误文本写进应用日志。
        newProcess.standardError = FileHandle.nullDevice

        outputPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                return
            }

            Task { @MainActor [weak self] in
                self?.consumeOutput(data)
            }
        }

        do {
            try newProcess.run()
        } catch {
            outputPipe.fileHandleForReading.readabilityHandler = nil
            throw UsageProviderError.launchFailed
        }

        process = newProcess
        standardInput = inputPipe.fileHandleForWriting
        standardOutput = outputPipe.fileHandleForReading
        initialized = false

        do {
            let initializeID = reserveRequestID()
            let initializeMessage = try encode(
                JSONRPCRequest(
                    id: initializeID,
                    method: "initialize",
                    params: InitializeParams(
                        clientInfo: ClientInfo(name: "UsageBar", version: "1.0.0"),
                        capabilities: InitializeCapabilities(experimentalAPI: true)
                    )
                )
            )
            _ = try await submit(id: initializeID, message: initializeMessage)

            let initializedMessage = try encode(
                JSONRPCNotification(
                    method: "initialized"
                )
            )
            try write(initializedMessage)
            initialized = true
        } catch let error as UsageProviderError {
            stop()
            throw error
        } catch {
            stop()
            throw UsageProviderError.protocolMismatch
        }
    }

    private func reserveRequestID() -> Int {
        defer { nextRequestID += 1 }
        return nextRequestID
    }

    private func submit(id: Int, message: Data) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            pendingRequests[id] = continuation
            timeoutTasks[id] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else {
                    return
                }
                self?.expireRequest(id)
            }

            do {
                try write(message)
            } catch {
                timeoutTasks.removeValue(forKey: id)?.cancel()
                pendingRequests.removeValue(forKey: id)?.resume(throwing: UsageProviderError.launchFailed)
            }
        }
    }

    private func expireRequest(_ id: Int) {
        timeoutTasks.removeValue(forKey: id)?.cancel()
        pendingRequests.removeValue(forKey: id)?.resume(throwing: UsageProviderError.requestTimedOut)
    }

    private func write(_ data: Data) throws {
        guard let standardInput else {
            throw UsageProviderError.launchFailed
        }
        var line = data
        line.append(0x0A)
        try standardInput.write(contentsOf: line)
    }

    private func consumeOutput(_ data: Data) {
        outputBuffer.append(data)

        while let newlineRange = outputBuffer.range(of: Data([0x0A])) {
            let line = outputBuffer.subdata(in: outputBuffer.startIndex..<newlineRange.lowerBound)
            outputBuffer.removeSubrange(outputBuffer.startIndex...newlineRange.lowerBound)
            consumeLine(line)
        }
    }

    private func consumeLine(_ data: Data) {
        guard !data.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return
        }

        if let requestID = requestID(from: object), let continuation = pendingRequests.removeValue(forKey: requestID) {
            timeoutTasks.removeValue(forKey: requestID)?.cancel()

            if let result = object["result"], JSONSerialization.isValidJSONObject(result),
               let resultData = try? JSONSerialization.data(withJSONObject: result) {
                continuation.resume(returning: resultData)
                return
            }

            continuation.resume(throwing: decodeError(from: object))
            return
        }

        if let method = object["method"] as? String,
           method == "account/rateLimits/updated" {
            onRateLimitsUpdated?()
        }
    }

    private func requestID(from object: [String: Any]) -> Int? {
        if let value = object["id"] as? Int {
            return value
        }
        if let value = object["id"] as? NSNumber {
            return value.intValue
        }
        return nil
    }

    private func decodeError(from object: [String: Any]) -> UsageProviderError {
        guard let error = object["error"] as? [String: Any],
              let message = error["message"] as? String
        else {
            return .protocolMismatch
        }

        let normalized = message.lowercased()
        if normalized.contains("not signed") || normalized.contains("unauthorized") || normalized.contains("login") {
            return .notSignedIn
        }
        return .unavailable("暂时无法读取 Usage，请稍后重试。")
    }

    private func clearConnection(resumingPendingWith error: Error) {
        let pending = pendingRequests
        pendingRequests.removeAll()
        timeoutTasks.values.forEach { $0.cancel() }
        timeoutTasks.removeAll()
        pending.values.forEach { $0.resume(throwing: error) }

        standardOutput?.readabilityHandler = nil
        standardInput?.closeFile()
        standardInput = nil
        standardOutput = nil
        process = nil
        outputBuffer.removeAll(keepingCapacity: false)
        initialized = false
    }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        try JSONEncoder().encode(value)
    }
}

private struct JSONRPCRequest<Params: Encodable>: Encodable {
    let jsonrpc = "2.0"
    let id: Int
    let method: String
    let params: Params?
}

private struct JSONRPCNotification: Encodable {
    let jsonrpc = "2.0"
    let method: String
}

private struct EmptyParams: Encodable {}

private struct ClientInfo: Encodable {
    let name: String
    let version: String
}

private struct InitializeCapabilities: Encodable {
    let experimentalAPI: Bool

    private enum CodingKeys: String, CodingKey {
        case experimentalAPI = "experimentalApi"
    }
}

private struct InitializeParams: Encodable {
    let clientInfo: ClientInfo
    let capabilities: InitializeCapabilities
}
