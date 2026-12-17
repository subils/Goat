import AppKit
import HerdrKit
import SwiftUI

// The row views ⌘K search lists panes with. The ⌃Tab switcher that shared them
// is gone; they stay in this file so changes to them still merge.

struct PaneRowLabel: View {
    @ObservedObject var model: AppModel
    let entry: AppModel.AttachedEntry

    var body: some View {
        HStack(spacing: ui(9)) {
            switch entry {
            case .agent(let entry):
                ProgramMark(kind: entry.agent.agent).frame(width: ui(16))
                Text(entry.title)
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                AgentStatusGlyph(status: entry.agent.status, unreadDone: model.isUnread(entry))
                Spacer(minLength: ui(8))
                if entry.agent.status == .blocked {
                    Text("needs input")
                        .font(.system(size: ui(11.5)))
                        .foregroundStyle(Theme.needsInputText)
                }
                RowTrailing(
                    model: model,
                    text: "\(entry.agent.agent) · \(model.spaceName(deviceID: entry.device.id, workspaceID: entry.agent.workspaceID))",
                    device: entry.device
                )
            case .terminal(let entry):
                Image(systemName: "terminal")
                    .font(.system(size: ui(12)))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: ui(16))
                Text(entry.title)
                    .font(.system(size: ui(13)))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer(minLength: ui(8))
                RowTrailing(
                    model: model,
                    text: String(localized: "Terminal · \(model.spaceName(deviceID: entry.device.id, workspaceID: entry.pane.workspaceID))"),
                    device: entry.device
                )
            }
        }
    }
}

/// The right end of a ⌘K row: a detail line and, with several devices, the device chip.
struct RowTrailing: View {
    @ObservedObject var model: AppModel
    let text: String
    let device: Device

    var body: some View {
        HStack(spacing: ui(5)) {
            Text(text)
                .font(.system(size: ui(11.5)))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
            if model.showsDeviceBadges {
                DeviceChip(device: device)
            }
        }
    }
}

/// A key and what it does, in the footer of ⌘K.
struct KeyHint: View {
    let key: String
    let label: LocalizedStringKey

    var body: some View {
        HStack(spacing: ui(4)) {
            Text(key)
                .font(.system(size: ui(10), weight: .medium))
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, ui(4))
                .frame(height: ui(16))
                .background(Theme.itemWash, in: RoundedRectangle(cornerRadius: ui(4)))
            Text(label)
                .font(.system(size: ui(10.5)))
                .foregroundStyle(Theme.textGhost)
        }
    }
}
