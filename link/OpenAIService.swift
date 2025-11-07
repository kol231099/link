//
//  OpenAIService.swift
//  link
//
//  Created by Codex on 2025/11/6.
//

import Foundation

enum AIProcessingError: Error, LocalizedError {
    case apiKeyMissing
    case invalidResponse
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .apiKeyMissing:
            return "OpenAI API Key 未設定或無效"
        case .invalidResponse:
            return "AI 服務回傳資料格式不正確"
        case .decodingFailed:
            return "無法解析 AI 回傳的 JSON 內容"
        }
    }
}

/// Handles requests to OpenAI Responses API to produce summaries for shared clips.
final class OpenAIService {
    private let apiKey: String
    private let session: URLSession

    init(apiKey: String, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    static func makeDefault() throws -> OpenAIService {
        guard let key = ProcessInfo.processInfo.environment["OPENAI_API_KEY"],
              key.isEmpty == false else {
            throw AIProcessingError.apiKeyMissing
        }
        return OpenAIService(apiKey: key)
    }

    func summarize(url: URL, note: String? = nil) async throws -> ClipSummary {
        var request = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
        request.httpMethod = "POST"
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")

        let systemPrompt = """
        你是一位短影音整理助理。請始終以 JSON 物件輸出，結構需符合：
        {
          "title": string,
          "summary": string,
          "category": string,
          "action": { "description": string, "date": string } 或 null
        }
        規則：
        - title：6 至 12 個繁體中文字，明確描述影片主題、人物或事件，禁止使用「精彩影片」「短片分享」等空泛詞。
        - summary：20 至 40 個字，描述影片亮點或可行動的資訊，避免與 title 重複。
        - category：從 ["電影","影集","娛樂","美食","旅遊","音樂","體育","科技","生活","學習","時事","其他"] 中擇一。
        - action：若文字包含明確日期或活動，輸出 description（20 字內）與 ISO 8601 日期（例如 2025-12-31 或 2025-12-31T19:30）。若沒有請回傳 null。
        - 若無法取得內容，請將 title 設為網址主機名稱、summary 留空、category 為 "其他"，action 為 null。
        僅輸出符合上述架構的 JSON，不附加說明。
        """

        var noteBlock = ""
        if let note, note.isEmpty == false {
            noteBlock = "使用者備註：\(note)\n"
        }

        let userPrompt = """
        影片連結：\(url.absoluteString)
        \(noteBlock)若無法直接取得影片內容，請根據可取得的公開資訊回應，必要時可提示應補充的資訊。
        """

        let body = ChatCompletionRequest(
            model: "gpt-4o-mini",
            messages: [
                .init(role: "system", content: systemPrompt),
                .init(role: "user", content: userPrompt)
            ],
            temperature: 0.3,
            responseFormat: .init(type: "json_object")
        )

        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIProcessingError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
#if DEBUG
            if let raw = String(data: data, encoding: .utf8) {
                print("❗️OpenAI HTTP error (\(httpResponse.statusCode)):", raw)
            }
#endif
            if httpResponse.statusCode == 401 {
                throw AIProcessingError.apiKeyMissing
            }
            throw AIProcessingError.invalidResponse
        }

        let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let message = decoded.choices.first?.message.content,
              let jsonData = message.data(using: .utf8)
        else {
            #if DEBUG
            if let raw = String(data: data, encoding: .utf8) {
                print("⚠️ OpenAI raw response (no message):", raw)
            }
            #endif
            throw AIProcessingError.decodingFailed
        }
        do {
            return try JSONDecoder().decode(ClipSummary.self, from: jsonData)
        } catch {
            if let jsonObject = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
                let title = jsonObject["title"] as? String ?? "未命名"
                let summary = jsonObject["summary"] as? String ?? ""
                let category = jsonObject["category"] as? String ?? "其他"
                var action: ClipSummary.Action?
                if let actionDict = jsonObject["action"] as? [String: Any] {
                    let description = actionDict["description"] as? String
                    let date = actionDict["date"] as? String
                    if let description {
                        action = ClipSummary.Action(description: description, date: date)
                    }
                }
                return ClipSummary(title: title, summary: summary, category: category, action: action)
            }
            #if DEBUG
            if let raw = String(data: data, encoding: .utf8) {
                print("⚠️ OpenAI raw response:", raw)
            }
            #endif
            throw AIProcessingError.decodingFailed
        }
    }
}

struct ChatCompletionRequest: Encodable {
    struct Message: Encodable {
        let role: String
        let content: String
    }

    struct ResponseFormat: Encodable {
        let type: String

        enum CodingKeys: String, CodingKey {
            case type
        }
    }

    let model: String
    let messages: [Message]
    let temperature: Double
    let responseFormat: ResponseFormat

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case temperature
        case responseFormat = "response_format"
    }
}

struct ChatCompletionResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String
        }
        let message: Message
    }

    let choices: [Choice]
}

struct ClipSummary: Codable {
    struct Action: Codable {
        let description: String
        let date: String?
    }

    let title: String
    let summary: String
    let category: String
    let action: Action?
}
