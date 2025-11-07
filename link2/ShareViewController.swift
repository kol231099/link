//
//  ShareViewController.swift
//  link2
//
//  Created by 鄭亦廷 on 2025/11/6.
//

import Social
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: SLComposeServiceViewController {

    override func isContentValid() -> Bool {
        true
    }

    override func didSelectPost() {
        resolveSharedURL { [weak self] sharedURL in
            guard let self = self else {
                return
            }
            guard let sharedURL = sharedURL else {
                presentAlert(title: "匯入失敗", message: "沒有偵測到可用的連結。")
                completeExtension()
                return
            }

            commitShare(url: sharedURL)
        }
    }

    override func configurationItems() -> [Any]! {
        []
    }

    private func commitShare(url: URL) {
        let payload = SharePayload(url: url, title: contentText.isEmpty ? nil : contentText)
        if let jsonData = try? JSONEncoder().encode(payload) {
            let base64 = jsonData.base64EncodedString()
            UIPasteboard.general.string = url.absoluteString
            if let importURL = URL(string: "link://import?payload=\(base64.urlEncoded)") {
                extensionContext?.open(importURL, completionHandler: nil)
            }
        }

        completeExtension()
    }

    private func resolveSharedURL(completion: @escaping (URL?) -> Void) {
        guard let extensionItem = extensionContext?.inputItems.first as? NSExtensionItem else {
            completion(nil)
            return
        }

        let providers = extensionItem.attachments ?? []
        if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }) {
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                let url = (item as? URL)
                    ?? (item as? NSURL)?.absoluteURL
                    ?? (item as? String).flatMap { URL(string: $0) }
                DispatchQueue.main.async {
                    completion(url)
                }
            }
            return
        }

        if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.text.identifier) }) {
            provider.loadItem(forTypeIdentifier: UTType.text.identifier, options: nil) { item, _ in
                let text = item as? String
                let url = text
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .flatMap { URL(string: $0) }
                DispatchQueue.main.async {
                    completion(url)
                }
            }
            return
        }

        completion(nil)
    }

    private func presentAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        DispatchQueue.main.async { [weak self] in
            self?.present(alert, animated: true)
        }
    }

    private func completeExtension() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }
}

private struct SharePayload: Codable {
    let url: URL
    let title: String?
}

private extension String {
    var urlEncoded: String {
        addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? self
    }
}
