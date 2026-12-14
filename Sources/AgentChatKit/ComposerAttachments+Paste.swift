import Foundation
import UniformTypeIdentifiers

extension ComposerAttachments {
    /// A paste reserves its tray before the provider has even begun returning the data.
    @discardableResult
    func pastePicture(from provider: NSItemProvider) -> Task<Void, Never> {
        importAttachments {
            let data: Data? = await withCheckedContinuation { continuation in
                _ = provider.loadDataRepresentation(for: .image) { @Sendable data, _ in
                    continuation.resume(returning: data)
                }
            }
            if let data { await self.add(data) }
        }
    }
}
