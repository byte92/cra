import SwiftUI

extension View {
    /// Max has a fixed feed. Keep the standard picker and its Stable lookup exclusive to the official build.
    @ViewBuilder
    func updateChannelRow(for source: UpdateSource) -> some View {
        if source.supportsChannelSelection {
            self
        } else {
            SettingsCardRow {
                Text(L10n.tr("Update channel")).font(.system(size: Design.TypeSize.body))
            } trailing: {
                Text(source.rawValue).foregroundStyle(.secondary)
            }
            .settingsSearchTarget("Update channel")
        }
    }
}
