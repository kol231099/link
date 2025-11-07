//
//  ContentView.swift
//  link
//
//  Created by 鄭亦廷 on 2025/11/6.
//

import SwiftUI
import Combine
#if canImport(UIKit)
import UIKit
#endif

struct ContentView: View {
    @EnvironmentObject private var store: ClipStore
    @Environment(\.openURL) private var openURLAction
    @State private var urlString: String = ""
    @State private var validationMessage: String?
    @FocusState private var isURLFieldFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                inputCard
                clipsList
            }
            .padding(.horizontal)
            .padding(.top, 24)
            .navigationTitle("Link 收件匣")
            .background(Color(.systemGroupedBackground))
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") {
                        isURLFieldFocused = false
                    }
                }
            }
        }
    }

    private var inputCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("貼上短影音連結")
                .font(.headline)

            TextField("https://...", text: $urlString)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .textFieldStyle(.roundedBorder)
                .focused($isURLFieldFocused)

            if let validationMessage {
                Text(validationMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("新增連結") {
                    addFromTextField()
                }
                .buttonStyle(.borderedProminent)

                Button("從剪貼簿導入") {
                    store.importFromClipboard()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding()
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 4)
    }

    private var clipsList: some View {
        Group {
            if store.clips.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("還沒有收集任何影片連結")
                        .font(.headline)
                    Text("先貼上一個連結或透過分享面板的 Link Extension 導入。")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 18) {
                        ForEach(store.clips) { clip in
                            ClipRow(clip: clip)
                                .onTapGesture {
                                    openURLAction(clip.originalURL)
                                }
                                .contextMenu {
                                    Button(role: .destructive) {
                                        store.removeClip(clip)
                                    } label: {
                                        Label("刪除", systemImage: "trash")
                                    }
                                }
                        }
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 20)
                }
            }
        }
        .animation(.default, value: store.clips)
    }

    private func addFromTextField() {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.hasPrefix("http") == true
        else {
            validationMessage = "請輸入合法的 http(s) 連結"
            return
        }

        validationMessage = nil
        store.addClip(from: url)
        urlString.removeAll()
        isURLFieldFocused = false
    }
}

private struct ClipRow: View {
    let clip: ClipItem
    private let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(clip.displayTitle)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer()
                if !clip.processingStateLabel.isEmpty {
                    Text(clip.processingStateLabel)
                        .font(.caption2)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.15))
                        .clipShape(Capsule())
                }
                if !clip.category.isEmpty {
                    Text(clip.category)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .foregroundStyle(Color.accentColor)
                        .background(Color.accentColor.opacity(0.12))
                        .clipShape(Capsule())
                }
            }

            if let bodyText = clipBodyText {
                Text(bodyText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Text(dateFormatter.string(from: clip.createdAt))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(uiColor: .secondarySystemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.black.opacity(0.04), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 6)
    }

    private var clipBodyText: String? {
        switch clip.processingState {
        case .pendingAnalysis:
            return "AI 正在分析此連結..."
        case .analyzed:
            return clip.summary.isEmpty ? nil : clip.summary
        case .failed:
            return clip.summary
        }
    }
}

private extension ClipItem {
    var processingStateLabel: String {
        switch processingState {
        case .pendingAnalysis:
            return "分析中"
        case .analyzed:
            return ""
        case .failed:
            return "AI 失敗"
        }
    }

    var displayTitle: String {
        if !title.isEmpty {
            return title
        }
        return originalURL.host ?? "未命名"
    }
}

#Preview {
    ContentView()
        .environmentObject(ClipStore())
}

// MARK: - Models & Store

/// Represents one saved short-form video reference.
struct ClipItem: Identifiable, Codable, Equatable {
    enum ProcessingState: String, Codable {
        case pendingAnalysis
        case analyzed
        case failed
    }

    let id: UUID
    var originalURL: URL
    var title: String
    var summary: String
    var category: String
    var createdAt: Date
    var processingState: ProcessingState
    var calendarEventIdentifier: String?

    init(id: UUID = UUID(),
         originalURL: URL,
         title: String = "",
         summary: String = "",
         category: String = "",
         createdAt: Date = .init(),
         processingState: ProcessingState = .pendingAnalysis,
         calendarEventIdentifier: String? = nil) {
        self.id = id
        self.originalURL = originalURL
        self.title = title
        self.summary = summary
        self.category = category
        self.createdAt = createdAt
        self.processingState = processingState
        self.calendarEventIdentifier = calendarEventIdentifier
    }
}

/// Simple persistence + mock AI pipeline while App Group & real backend are not available.
@MainActor
final class ClipStore: ObservableObject {
    @Published private(set) var clips: [ClipItem] = []
    @Published var lastErrorMessage: String?

    private let storageKey = "savedClips"
    private let defaults = UserDefaults.standard
    private let backendService: IngestService?
    private let aiService: OpenAIService?
    private let calendarManager = CalendarManager()

    init() {
        backendService = try? IngestService.makeDefault()
        aiService = try? OpenAIService.makeDefault()
        load()
    }

    func handleIncomingURL(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host == "import"
        else { return }

        if let payloadItem = components.queryItems?.first(where: { $0.name == "payload" })?.value {
            importPayloadString(payloadItem)
        } else if let urlString = components.queryItems?.first(where: { $0.name == "url" })?.value,
                  let incomingURL = URL(string: urlString) {
            addClip(from: incomingURL, suggestedTitle: components.queryItems?.first(where: { $0.name == "title" })?.value)
        }
    }

    func addClip(from url: URL, suggestedTitle: String? = nil) {
        var clip = ClipItem(originalURL: url)
        clip.title = suggestedTitle ?? defaultTitle(for: url)
        clip.category = defaultCategory(for: url)
        clip.summary = placeholderSummary(for: clip)
        clip.processingState = .pendingAnalysis
        clips.insert(clip, at: 0)
        persist()

        let referenceNote = suggestedTitle
        Task {
            await analyzeClip(withID: clip.id, referenceNote: referenceNote)
        }
    }

    func removeClips(at offsets: IndexSet) {
        clips.remove(atOffsets: offsets)
        persist()
    }

    func removeClip(_ clip: ClipItem) {
        if let index = clips.firstIndex(where: { $0.id == clip.id }) {
            clips.remove(at: index)
            persist()
        }
    }

    func importFromClipboard() {
        #if canImport(UIKit)
        if let string = UIPasteboard.general.string, let url = URL(string: string) {
            addClip(from: url)
        }
        #endif
    }

    private func importPayloadString(_ payload: String) {
        guard let decodedData = Data(base64Encoded: payload)
        else { return }

        do {
            let dto = try JSONDecoder().decode(SharePayload.self, from: decodedData)
            addClip(from: dto.url, suggestedTitle: dto.title)
        } catch {
            // Silent failure, payload was likely malformed.
        }
    }

    private func defaultTitle(for url: URL) -> String {
        if let host = url.host {
            return host.replacingOccurrences(of: "www.", with: "")
        }
        return "未命名連結"
    }

    private func defaultCategory(for url: URL) -> String {
        guard let host = url.host else { return "其他" }

        if host.contains("instagram") { return "Instagram" }
        if host.contains("youtube") { return "YouTube" }
        if host.contains("tiktok") { return "TikTok" }
        return "其他"
    }

    private func placeholderSummary(for _: ClipItem) -> String { "" }

    private func persist() {
        guard let data = try? JSONEncoder().encode(clips) else { return }
        defaults.set(data, forKey: storageKey)
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let saved = try? JSONDecoder().decode([ClipItem].self, from: data)
        else { return }
        clips = saved
    }

    private func analyzeClip(withID id: UUID, referenceNote: String?) async {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }

        clips[index].processingState = .pendingAnalysis

        do {
            let summary: ClipSummary
            if let backendService {
                summary = try await backendService.analyze(url: clips[index].originalURL, note: referenceNote)
            } else if let aiService {
                summary = try await aiService.summarize(url: clips[index].originalURL, note: referenceNote)
            } else {
                throw AnalysisServiceError.endpointMissing
            }

            if summary.title.isEmpty == false {
                clips[index].title = summary.title
            }
            if summary.category.isEmpty == false {
                clips[index].category = summary.category
            }
            clips[index].summary = summary.summary.isEmpty ? placeholderSummary(for: clips[index]) : summary.summary
            clips[index].processingState = .analyzed
            if let action = summary.action {
                do {
                    let identifier = try await calendarManager.upsertEvent(for: clips[index], action: action)
                    clips[index].calendarEventIdentifier = identifier
                } catch {
#if DEBUG
                    print("⚠️ Calendar write failed:", error)
#endif
                }
            } else {
                clips[index].calendarEventIdentifier = nil
            }
#if DEBUG
            print("✅ OpenAI summary success for", clips[index].originalURL.absoluteString)
#endif
            persist()
        } catch {
            clips[index].processingState = .failed
            clips[index].summary = "AI 分析失敗：\(error.localizedDescription)"
            lastErrorMessage = "\(error.localizedDescription)\n詳情請查看 Xcode Console。"
#if DEBUG
            print("❌ OpenAI summarize failed:", error)
#endif
            persist()
        }
    }
}

private struct SharePayload: Codable {
    let url: URL
    let title: String?
}
