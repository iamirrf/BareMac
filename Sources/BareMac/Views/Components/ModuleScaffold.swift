import BareMacCore
import SwiftUI

/// What a module screen is showing.
enum ModuleState: Equatable {
    case notScanned
    case scanning(ScanProgress?)
    case failed(String)
    case empty
    case content
}

extension ScanTask {
    /// The screen state for a task: results win over a running rescan, so the list
    /// never disappears while BareMac re-measures.
    func moduleState(isEmpty: (Value) -> Bool) -> ModuleState {
        if let value { return isEmpty(value) ? .empty : .content }
        switch status {
        case .running: return .scanning(progress)
        case .failed: return .failed(errorMessage ?? "Something went wrong.")
        case .idle, .finished: return .notScanned
        }
    }
}

/// The number at the top of a list, with two or three words after it.
struct Headline {
    var bytes: Int64?
    var text: String?
    var caption: String
}

/// Copy for a list that wasn't scanned yet or turned up nothing. The longer sentence is
/// a tooltip, so the screen itself stays quiet.
struct ModuleCopy {
    var readyTitle: String
    var readyMessage: String
    var emptyTitle: String
    var emptyMessage: String
    var emptySymbol: String = "checkmark"
}

/// The shared layout of every list: one number, the controls, the content, and the bar
/// that moves what you ticked.
struct ModuleScaffold<Accessory: View, Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let module: Module
    let state: ModuleState
    var headline: Headline?
    var copy: ModuleCopy
    var rescanProgress: ScanProgress?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if state == .content, let headline {
                    HeadlineNumber(headline: headline)
                }
                if rescanProgress != nil {
                    ProgressView().controlSize(.small).accessibilityLabel("Scanning again")
                }
                Spacer(minLength: 12)
                accessory
            }
            .frame(minHeight: 34)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)

            if let report = model.clean.report, model.clean.reportModule == module {
                ResultBanner(report: report)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            if let notice = model.notice {
                NoticeBanner(text: notice) { model.notice = nil }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
            }

            Group {
                switch state {
                case .notScanned:
                    StateMessage(symbol: module.symbol, title: copy.readyTitle, detail: copy.readyMessage) {
                        if module != .uninstaller {
                            Button("Scan") { model.scan(module) }.goldButton().keyboardShortcut(.defaultAction)
                        }
                    }
                case let .scanning(progress):
                    ScanningView(progress: progress) { model.stop(module) }
                case let .failed(message):
                    StateMessage(symbol: "exclamationmark.triangle", title: "BareMac couldn't finish", detail: message, showsDetail: true) {
                        Button("Try Again") { model.scan(module) }.goldButton()
                    }
                case .empty:
                    StateMessage(symbol: copy.emptySymbol, title: copy.emptyTitle, detail: copy.emptyMessage) { EmptyView() }
                case .content:
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if module.canClean, state == .content {
                let selection = model.checked(for: module)
                CleanBar(count: selection.count, bytes: selection.bytes, isEnabled: model.canClean(module)) {
                    model.requestClean(module)
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: model.clean.report?.batchID)
    }
}

extension ModuleScaffold where Accessory == EmptyView {
    init(module: Module, state: ModuleState, headline: Headline? = nil, copy: ModuleCopy, rescanProgress: ScanProgress? = nil, @ViewBuilder content: () -> Content) {
        self.init(module: module, state: state, headline: headline, copy: copy, rescanProgress: rescanProgress, accessory: { EmptyView() }, content: content)
    }
}

/// One symbol, one line, one button.
private struct StateMessage<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String
    var showsDetail = false
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: symbol).font(.system(size: 54, weight: .ultraLight)).foregroundStyle(Neutral.sand).accessibilityHidden(true)
            Text(title).font(.system(size: 22, weight: .light)).multilineTextAlignment(.center)
                .help(detail)
                .accessibilityHint(detail)
            if showsDetail { Text(detail).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420) }
            actions
        }
        .padding(32)
    }
}

/// "2.31 GB can go", animating between values.
struct HeadlineNumber: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let headline: Headline

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(headline.bytes.map { Format.bytes($0) } ?? headline.text ?? "")
                .font(.system(size: 26, weight: .light))
                .monospacedDigit()
                .contentTransition(.numericText())
                .help(headline.bytes.map { ByteText.exact($0) } ?? "")
            Text(headline.caption)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(headline.bytes.map(Format.spokenBytes) ?? headline.text ?? "") \(headline.caption)")
        .animation(reduceMotion ? nil : .snappy, value: headline.bytes)
    }
}

/// What BareMac has counted so far. It names the folder only when locations are on.
struct ScanningView: View {
    let progress: ScanProgress?
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text(progress.map { "\($0.phase)…" } ?? "Starting…").font(.system(size: 22, weight: .light))
            Group {
                if let fraction = progress?.fraction {
                    ProgressView(value: min(max(fraction, 0), 1))
                } else {
                    ProgressView().progressViewStyle(.linear)
                }
            }
            .frame(width: 280)
            .accessibilityLabel("Scanning progress")
            .accessibilityValue(progress?.fraction.map { "\(Int(($0 * 100).rounded())) percent" } ?? "In progress")
            if let path = progress?.currentPath { PathLine(path: path).frame(maxWidth: 460) }
            Button("Stop", action: onStop).clearButton().keyboardShortcut(.cancelAction)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }
}

/// What you ticked, and the one button that moves it. It opens the exact list first.
struct CleanBar: View {
    let count: Int
    let bytes: Int64
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(count == 0 ? "Nothing selected" : Format.count(count, "item"))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Button(action: action) { Text(count == 0 ? "Move to Trash" : "Move \(Format.bytes(bytes)) to Trash").monospacedDigit() }
                .goldButton()
                .disabled(!isEnabled)
                .help("You see the exact list first. Nothing moves until you confirm.")
                .accessibilityLabel("Move \(Format.spokenBytes(bytes)) to Trash")
        }
        .padding(.horizontal, 22)
        .frame(height: 58)
        .background(Neutral.umber.opacity(0.92))
        .overlay(alignment: .top) { Rectangle().fill(Neutral.ivory.opacity(0.08)).frame(height: 1) }
    }
}

/// "Moved 1.2 GB to the Trash" with Undo.
struct ResultBanner: View {
    @Environment(AppModel.self) private var model
    let report: CleanReport

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: report.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title2)
                .foregroundStyle(report.failures.isEmpty ? Neutral.ivory : Neutral.ochre)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text("Empty the Trash in Finder to get the space back.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ForEach(report.failures.prefix(3)) { failure in
                    Text("“\(failure.entry.label)” stayed: \(failure.reason)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if report.failures.count > 3 {
                    Text("…and \(report.failures.count - 3) more. See History for details.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if !report.moved.isEmpty {
                Button("Undo") {
                    model.restore(report.moved.map(\.record))
                    model.clean.dismissReport()
                }
                .clearButton()
            }
            Button {
                model.clean.dismissReport()
            } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold))
            }
            .buttonStyle(.borderless)
            .help("Dismiss")
            .accessibilityLabel("Dismiss")
        }
        .padding(14)
        .glass(.rounded(16), tint: nil)
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        if report.moved.isEmpty { return "Nothing was moved" }
        return "Moved \(Format.bytes(report.movedBytes)) to the Trash (\(Format.count(report.moved.count, "item")))"
    }
}

/// A one-line message with a close button.
struct NoticeBanner: View {
    let text: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(.tint)
            Text(text).font(.callout)
            Spacer()
            Button(action: onClose) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                .buttonStyle(.borderless)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
        }
        .padding(12)
        .glass(.rounded(14))
    }
}

/// One line and one button; the why is a tooltip.
struct PermissionBanner: View {
    var title = "macOS is hiding some files"
    var message = "macOS hides your Trash, device backups and App Store app caches until you allow it. BareMac only reads names and sizes, and never sends anything anywhere."

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock").foregroundStyle(Neutral.sand)
            Text(title).font(.system(size: 13, weight: .medium))
            Spacer(minLength: 12)
            Button("Allow…") { Workspace.openFullDiskAccessSettings() }
                .clearButton()
                .help("Opens Full Disk Access in System Settings. BareMac notices on its own when it's on.")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Neutral.ivory.opacity(0.07)))
        .help(message)
        .accessibilityElement(children: .contain)
        .accessibilityHint(message)
    }
}

/// Small rounded label, for example "Suggested" or "Info only".
struct Tag: View {
    let text: String
    var symbol: String?
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 3) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(tint.opacity(0.12), in: Capsule())
    }
}
