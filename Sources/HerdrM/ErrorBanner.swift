import SwiftUI

/// What went wrong, at the foot of the window instead of in an alert: it blocks nothing,
/// goes away by itself after a while or with a click, and a new error replaces it.
struct ErrorBanner: View {
    @ObservedObject var model: AppModel
    @State private var shown: String?
    @State private var hide: Task<Void, Never>?

    var body: some View {
        ZStack {
            if let shown {
                HStack(alignment: .firstTextBaseline, spacing: ui(8)) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.warning)
                    Text(shown)
                        .foregroundStyle(Theme.text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: ui(460), alignment: .leading)
                    Button { model.actionError = nil } label: {
                        Image(systemName: "xmark").font(.system(size: ui(10), weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.textTertiary)
                    .help("Dismiss")
                }
                .font(.system(size: ui(12.5)))
                .padding(.horizontal, ui(14))
                .padding(.vertical, ui(10))
                // As wide as the message, up to a few hundred points, then it wraps.
                .fixedSize()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: ui(10), style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: ui(10), style: .continuous).strokeBorder(Theme.hairline))
                .shadow(color: .black.opacity(0.15), radius: ui(10), y: ui(3))
                .padding(.bottom, ui(18))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.move ?? Motion.quick, value: shown)
        .onChange(of: model.actionError, initial: true) { _, error in
            shown = error
            hide?.cancel()
            guard error != nil else { return }
            hide = Task {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                if model.actionError == error { model.actionError = nil }
            }
        }
    }
}
