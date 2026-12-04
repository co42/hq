import Foundation
import HQKit

extension AppModel {
    func saveAttentionSoon() {
        guard attentionSave == nil else { return }
        attentionSave = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self else { return }
            self.attentionSave = nil
            self.storage?.save(seen: self.seen)
        }
    }

    /// At quit: what the last second changed.
    func saveAttentionNow() {
        attentionSave?.cancel()
        attentionSave = nil
        storage?.save(seen: seen)
    }
}
