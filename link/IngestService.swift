//
//  IngestService.swift
//  link
//
//  Created by Codex on 2025/11/7.
//

import Foundation

enum AnalysisServiceError: LocalizedError {
    case endpointMissing
    case invalidURL
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .endpointMissing:
            return "尚未設定 FastAPI 伺服器的 URL"
        case .invalidURL:
            return "無法建立分析服務的 URL"
        case .invalidResponse:
            return "後端分析服務回傳資料格式不正確"
        }
    }
}

/// 封裝與 FastAPI 後端溝通，後端會負責抓影片語音、字幕與說明文字，再輸出 ClipSummary。
final class IngestService {
    private let endpoint: URL
    private let session: URLSession

    init(endpoint: URL, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    /// 讀取環境變數 INGEST_ENDPOINT，或 fallback 到 http://localhost:8000/ingest
    static func makeDefault() throws -> IngestService {
        if let value = ProcessInfo.processInfo.environment["INGEST_ENDPOINT"],
           let url = URL(string: value), !value.isEmpty {
            return IngestService(endpoint: url)
        }

        guard let defaultURL = URL(string: "http://localhost:8000/ingest") else {
            throw AnalysisServiceError.invalidURL
        }
        return IngestService(endpoint: defaultURL)
    }

    func analyze(url: URL, note: String?) async throws -> ClipSummary {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.addValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")

        var items: [URLQueryItem] = [URLQueryItem(name: "url", value: url.absoluteString)]
        if let note, !note.isEmpty {
            items.append(URLQueryItem(name: "note", value: note))
        }

        var components = URLComponents()
        components.queryItems = items
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200...299).contains(httpResponse.statusCode) else {
            throw AnalysisServiceError.invalidResponse
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(ClipSummary.self, from: data)
        } catch {
#if DEBUG
            if let raw = String(data: data, encoding: .utf8) {
                print("⚠️ IngestService raw response:", raw)
            }
#endif
            throw error
        }
    }
}
