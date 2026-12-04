import UIKit
import SwiftUI
import UniformTypeIdentifiers

final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        Task { await receive() }
    }

    private func receive() async {
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let providers = items.flatMap { $0.attachments ?? [] }
        do {
            var text = items.compactMap { $0.attributedContentText?.string }.joined(separator: "\n")
            var data: Data?
            if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) {
                data = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, Error>) in
                    _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { bytes, error in
                        if let bytes { continuation.resume(returning: bytes) }
                        else { continuation.resume(throwing: error ?? NoticeError("分享的图片无法读取。")) }
                    }
                }
            } else if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) }) {
                let raw = try await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil)
                if let string = raw as? String { text = string }
                else if let bytes = raw as? Data, let string = String(data: bytes, encoding: .utf8) { text = string }
            }
            guard data != nil || !text.isEmpty else { throw NoticeError("请从相册分享一张截图，或从文本菜单分享通知。") }
            embed(NoticeView(initialText: text, initialImage: data, finish: { [weak self] in self?.close() }))
        } catch {
            embed(VStack(spacing: 20) { Text(error.localizedDescription); Button("关闭") { [weak self] in self?.close() } }.padding())
        }
    }

    private func close() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }
    private func embed<Content: View>(_ content: Content) {
        let child = UIHostingController(rootView: content)
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(child.view)
        NSLayoutConstraint.activate([
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            child.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        child.didMove(toParent: self)
    }
}
