//
//  CalendarManager.swift
//  link
//
//  Created by Codex on 2025/11/7.
//

import Foundation
import EventKit

/// 負責請求使用者授權並在有日期資訊時新增行事曆事件。
@MainActor
final class CalendarManager {
    private let store = EKEventStore()
    private var didRequestAccess = false

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime]
        return formatter
    }()

    func upsertEvent(for clip: ClipItem, action: ClipSummary.Action) async throws -> String {
        try await requestAccessIfNeeded()

        let event = EKEvent(eventStore: store)
        event.calendar = store.defaultCalendarForNewEvents ?? store.calendars(for: .event).first
        event.title = action.description
        event.startDate = Self.parse(dateString: action.date) ?? Date()
        event.endDate = event.startDate.addingTimeInterval(60 * 60)
        event.notes = """
        來源：\(clip.originalURL.absoluteString)
        \(clip.summary)
        """

        try store.save(event, span: .thisEvent)
        return event.eventIdentifier
    }

    private func requestAccessIfNeeded() async throws {
        guard !didRequestAccess else { return }
        let granted = try await store.requestAccess(to: .event)
        didRequestAccess = true
        if !granted {
            throw NSError(domain: "CalendarManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "尚未允許存取行事曆"])
        }
    }

    private static func parse(dateString: String?) -> Date? {
        guard let dateString, !dateString.isEmpty else { return nil }
        if let date = isoFormatter.date(from: dateString) {
            return date
        }
        let dateOnlyFormatter = ISO8601DateFormatter()
        dateOnlyFormatter.formatOptions = [.withFullDate]
        return dateOnlyFormatter.date(from: dateString)
    }
}
