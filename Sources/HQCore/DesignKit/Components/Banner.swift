import SwiftUI

/// One problem under the toolbar, with its fix. Never an alert, never a toast.
struct InlineBanner: View {
    let message: String
    var detail: String?
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
            KitIcon.problem.image
                .foregroundStyle(Ink.attention.mark)
                .iconBaseline()
            VStack(alignment: .leading, spacing: Metric.lineGap) {
                Text(message).kitType(.titleStrong)
                if let detail {
                    Text(detail).kitType(.secondary).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: Space.sm)
            Button(actionTitle, action: action)
                .controlSize(.small)
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.sm)
        .background(Ink.neutralFill, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
    }
}
