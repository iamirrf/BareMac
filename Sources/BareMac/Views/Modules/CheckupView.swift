import BareMacCore
import SwiftUI

/// One calm look at the whole Mac: a plain headline, how full the disk is, and the
/// few things worth doing, each with its reason and one button.
struct CheckupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = CheckupStatus.compute(model: model)
        let scanning = model.isScanning(.checkup)
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let report = model.clean.report, model.clean.reportModule == .checkup {
                    ResultBanner(report: report)
                }
                if let notice = model.notice {
                    NoticeBanner(text: notice) { model.notice = nil }
                }
                HStack(alignment: .center, spacing: 32) {
                    StorageRing(disk: model.disk)
                        .frame(width: 168, height: 168)
                    VStack(alignment: .leading, spacing: 10) {
                        StatusBadge(level: status.level, scanning: scanning)
                        Text(scanning && status.items.isEmpty ? "Checking your Mac…" : status.headline)
                            .font(.system(size: 30, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if let disk = model.disk {
                            Text("\(Format.bytes(disk.availableForImportantUsageBytes)) free of \(Format.bytes(disk.totalBytes))")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(status.items.isEmpty ? "Nothing needs you" : "Worth doing")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    if status.items.isEmpty {
                        CheckupCard {
                            Label(scanning ? "Still checking. This takes a few seconds." : "No space, speed or safety problems found.",
                                  systemImage: scanning ? "hourglass" : "checkmark.circle")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        CheckupCard {
                            VStack(spacing: 0) {
                                ForEach(Array(status.items.enumerated()), id: \.element.id) { index, item in
                                    if index > 0 { Divider().padding(.leading, 46) }
                                    CheckupRow(item: item)
                                }
                            }
                        }
                    }
                }

                SafetyPromise()
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 30)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Check-up")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.scan(.checkup) } label: { Label("Check Again", systemImage: "arrow.clockwise") }
                    .disabled(scanning)
                    .help("Check your Mac again (⌘R)")
            }
        }
        .onAppear { model.monitor.attach() }
        .onDisappear { model.monitor.detach() }
    }
}

private struct StatusBadge: View {
    let level: CheckupStatus.Level
    let scanning: Bool

    var body: some View {
        let (text, symbol, tint): (String, String, Color) = if scanning {
            ("Checking", "hourglass", .secondary)
        } else {
            switch level {
            case .fine: ("All good", "checkmark.circle.fill", .green)
            case .worth: ("Worth a look", "info.circle.fill", .orange)
            case .urgent: ("Needs attention", "exclamationmark.circle.fill", .red)
            }
        }
        Label(text, systemImage: symbol)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(tint)
    }
}

/// A still ring: how much of the disk is used. No animation, no glow.
struct StorageRing: View {
    let disk: DiskSnapshot?

    var body: some View {
        let used = disk.map { $0.totalBytes > 0 ? 1 - Double($0.availableForImportantUsageBytes) / Double($0.totalBytes) : 0 } ?? 0
        let tint: Color = used > 0.9 ? .red : used > 0.8 ? .orange : .accentColor
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 14)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, used)))
                .stroke(tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(disk == nil ? "—" : Format.percent(used))
                    .font(.system(size: 30, weight: .semibold))
                    .monospacedDigit()
                Text("used").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(7)
        .accessibilityElement()
        .accessibilityLabel(disk == nil ? "Disk usage unknown" : "Disk \(Format.percent(used)) used")
    }
}

private struct CheckupRow: View {
    @Environment(AppModel.self) private var model
    let item: CheckupStatus.Item

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: item.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.body.weight(.semibold))
                Text(item.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if let button = item.button, let action = item.action {
                if action == .cleanSuggested {
                    Button(button) { perform(action) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.canClean(.checkup))
                } else {
                    Button(button) { perform(action) }
                }
            }
        }
        .padding(.vertical, 12)
    }

    private var color: Color {
        switch item.level {
        case .urgent: .red
        case .worth: .orange
        case .fine: .accentColor
        }
    }

    private func perform(_ action: CheckupStatus.Action) {
        switch action {
        case .cleanSuggested: model.requestClean(.checkup)
        case .open(let module): model.selection = module
        }
    }
}

struct CheckupCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator.opacity(0.6)))
    }
}

/// The three promises behind every clean, said once, where people decide.
struct SafetyPromise: View {
    var body: some View {
        HStack(alignment: .top, spacing: 22) {
            promise("eye", "You review first", "Nothing moves until you've seen the list.")
            promise("trash", "Trash, not delete", "Items go to the Trash, where they stay until you empty it.")
            promise("arrow.uturn.backward", "Put Back any time", "History returns anything to where it was.")
        }
        .padding(.top, 4)
    }

    private func promise(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
