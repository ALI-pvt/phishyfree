import Foundation

enum APIError: LocalizedError {
    case invalidBaseURL
    case httpError(Int, String)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL:
            return "Invalid backend URL. Expected e.g. http://127.0.0.1:8000"
        case .httpError(let code, let detail):
            return "HTTP \(code): \(detail)"
        }
    }
}

final class PhishGuardAPI {
    var baseURLString: String

    init(baseURLString: String = "http://127.0.0.1:8000") {
        self.baseURLString = baseURLString
    }

    private func endpoint(_ path: String) throws -> URL {
        let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed + path) else {
            throw APIError.invalidBaseURL
        }
        return url
    }

    private func perform<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let msg = String(data: data, encoding: .utf8) ?? "Request failed"
            throw APIError.httpError(http.statusCode, msg)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func postJSON<Body: Encodable, Out: Decodable>(_ path: String, body: Body) async throws -> Out {
        var req = URLRequest(url: try endpoint(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        return try await perform(req)
    }

    private func getJSON<Out: Decodable>(_ path: String) async throws -> Out {
        var req = URLRequest(url: try endpoint(path))
        req.httpMethod = "GET"
        return try await perform(req)
    }

    func checkURLs(_ urls: [String], deep: Bool) async throws -> [CheckResult] {
        try await postJSON("/api/check", body: UrlReq(urls: urls, deep: deep))
    }

    func scanText(_ text: String, deep: Bool) async throws -> TextScanResult {
        try await postJSON("/api/text", body: TextReq(text: text, deep: deep))
    }

    func checkTransaction(_ txn: TxnReq) async throws -> CheckResult {
        try await postJSON("/api/txn", body: txn)
    }

    func scanPDF(fileData: Data, filename: String) async throws -> PdfScanResult {
        let boundary = "----PhishGuardBoundary\(UUID().uuidString)"
        var req = URLRequest(url: try endpoint("/api/pdf"))
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: application/pdf\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        req.httpBody = body

        return try await perform(req)
    }

    func sendFeedback(id: Int, label: Int) async throws -> FeedbackResult {
        try await postJSON("/api/feedback", body: FbReq(id: id, label: label))
    }

    func retrain(kind: String) async throws -> RetrainResult {
        try await postJSON("/api/retrain", body: RtReq(kind: kind))
    }

    func fetchRecent(limit: Int = 25) async throws -> [RecentItem] {
        try await getJSON("/api/recent?n=\(limit)")
    }

    func fetchStats() async throws -> StatsResult {
        try await getJSON("/api/stats")
    }
}
