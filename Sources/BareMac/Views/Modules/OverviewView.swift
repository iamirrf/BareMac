import BareMacCore
import SwiftUI

/// The disk in one picture: what's used, what macOS can free, what's left.
struct OverviewView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 26) {
            if !model.hasFullDiskAccess { PermissionBanner() }
            Spacer(minLength: 0)
            if let disk = model.disk {
                VStack(spacing: 4) {
                    Text(Format.bytes(disk.availableForImportantUsageBytes))
                        .font(.system(size: 64, weight: .ultraLight)).monospacedDigit().contentTransition(.numericText())
                        .help(ByteText.exact(disk.availableForImportantUsageBytes))
                    Text("free of \(Format.bytes(disk.totalBytes))").font(.system(size: 16)).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                CapacityBar(disk: disk).frame(maxWidth: 560)
                HStack(spacing: 28) {
                    legend(Neutral.gold, "Used", disk.usedBytes - min(disk.purgeableBytes, disk.usedBytes))
                    if disk.purgeableBytes > 0 {
                        legend(Neutral.stone, "Purgeable", disk.purgeableBytes).help("macOS frees this on its own when it needs room.")
                    }
                    if let trash = model.trash.result, trash.isReadable, trash.total.allocatedBytes > 0 {
                        legend(Neutral.taupe, "In the Trash", trash.total.allocatedBytes)
                    }
                }
            } else {
                Text("BareMac couldn't read the disk's size.").foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                Button("Find Large Files") { model.review(.largeFiles) }.goldButton()
                Button("Open Trash in Finder") { Workspace.openTrash(home: model.environment.home) }.clearButton()
            }
        }
        .padding(26)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func legend(_ color: Color, _ title: String, _ bytes: Int64) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(.secondary)
            Text(Format.bytes(bytes)).monospacedDigit()
        }
        .font(.system(size: 13))
        .accessibilityElement(children: .combine)
    }
}

private struct CapacityBar: View {
    let disk: DiskSnapshot

    var body: some View {
        GeometryReader { geometry in
            let total = max(Double(disk.totalBytes), 1)
            let purgeable = Double(min(disk.purgeableBytes, disk.usedBytes))
            HStack(spacing: 2) {
                Rectangle().fill(Neutral.goldLine)
                    .frame(width: max(0, geometry.size.width * (Double(disk.usedBytes) - purgeable) / total))
                Rectangle().fill(Neutral.stone).frame(width: max(0, geometry.size.width * purgeable / total))
                Rectangle().fill(Neutral.ivory.opacity(0.10))
            }
            .clipShape(Capsule())
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityLabel("Disk usage")
        .accessibilityValue("\(Int((disk.usedFraction * 100).rounded())) percent used")
    }
}
