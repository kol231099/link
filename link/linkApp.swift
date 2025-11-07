//
//  linkApp.swift
//  link
//
//  Created by 鄭亦廷 on 2025/11/6.
//

import SwiftUI

@main
struct linkApp: App {
    @StateObject private var store = ClipStore()
    @State private var showAIError = false

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .onOpenURL { url in
                    store.handleIncomingURL(url)
                }
                .onChange(of: store.lastErrorMessage) { _, newValue in
                    showAIError = newValue != nil
                }
                .alert("AI 處理失敗", isPresented: $showAIError, actions: {
                    Button("知道了", role: .cancel) {
                        store.lastErrorMessage = nil
                    }
                }, message: {
                    Text(store.lastErrorMessage ?? "未知錯誤")
                })
        }
    }
}
