import Foundation

// MARK: - Requests (mirrors app.py Pydantic schemas)

struct UrlReq: Encodable {
    let urls: [String]
    let deep: Bool
}

struct TextReq: Encodable {
    let text: String
    let deep: Bool
}

struct TxnReq: Encodable {
    var amount: Double
    var hour: Int
    var is_new_device: Int
    var is_foreign: Int
    var merchant_risk: Double
    var txns_last_hour: Int
    var distance_from_home_km: Double
    var account_age_days: Int
    var amount_vs_avg: Double
}

struct FbReq: Encodable {
    let id: Int
    let label: Int
}

struct RtReq: Encodable {
    let kind: String
}

// MARK: - Responses

struct ReasonItem: Codable, Identifiable, Hashable {
    var id: String { "\(text)-\(impact)-\(effect)" }
    let text: String
    let impact: Double
    let effect: String

    var raisesRisk: Bool {
        effect.lowercased().contains("raises")
    }
}

struct CheckResult: Codable, Identifiable, Hashable {
    let id: Int
    let url: String
    let score: Double
    let verdict: String
    let reasons: [ReasonItem]
    let valid: Bool?
    let lookup: [[String]]?
}

struct TextScanResult: Codable {
    let verdict: String
    let score: Double
    let reasons: [ReasonItem]
    let links: [CheckResult]
}

struct PdfScanResult: Codable {
    let verdict: String
    let pdf_warnings: [String]
    let links: [CheckResult]
}

struct FeedbackResult: Codable {
    let ok: Bool
}

struct ConfusionMatrix: Codable {
    let tn: Int
    let fp: Int
    let fn: Int
    let tp: Int
}

struct EvalMetrics: Codable {
    let roc_auc: Double
    let pr_auc: Double
    let threshold: Double
    let precision: Double
    let recall: Double
    let f1: Double
    let false_positive_rate: Double
    let confusion: ConfusionMatrix
}

struct RetrainResult: Codable {
    let error: String?
    let feedback_used: Int?
    let before: EvalMetrics?
    let after: EvalMetrics?
}

struct RecentItem: Codable, Identifiable {
    let id: Int
    let kind: String
    let input: String
    let score: Double
    let verdict: String
    let reasons: [ReasonItem]
    let ts: Double
    let feedback: Int?
}

struct VerdictCount: Codable, Identifiable {
    var id: String { "\(kind)-\(verdict)" }
    let kind: String
    let verdict: String
    let n: Int
}

struct StatsResult: Codable {
    let counts: [VerdictCount]
    let metrics: [String: EvalMetrics]
    let comparison: [String: [String: EvalMetrics]]
    let feedback_used: [String: Int]
}
