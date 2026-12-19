import BareMacCore
import SwiftUI

/// One look at the whole Mac: a health score with its reasons, and everything worth
/// doing, each measured. Run moves the suggested items in one go, after the usual
/// review sheet.
struct CheckupView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let health = HealthScore.compute(model: model)
        let scanning = model.isScanning(.checkup)
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 26) {
                    HStack(alignment: .center, spacing: 34) {
                        HealthOrb(score: health.score, scanning: scanning)
                            .frame(width: 220, height: 220)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(health.label)
                                .font(.system(size: 44, weight: .semibold, design: .rounded))
                            Text("Health \(health.score) out of 100")
                                .font(.title3).foregroundStyle(.secondary)
                                .contentTransition(.numericText())
                            if health.deductions.isEmpty {
                                Label("Nothing is holding your Mac back right now.", systemImage: "checkmark.seal")
                                    .foregroundStyle(.green)
                            }
                            ForEach(health.deductions) { deduction in
                                Button {
                                    model.selection = deduction.module
                                } label: {
                                    Label("\(deduction.reason)  −\(deduction.points)", systemImage: "arrow.down.right")
                                        .font(.callout)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                            }
                            if scanning {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.small)
                                    Text("Checking your Mac…").font(.callout).foregroundStyle(.secondary)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 10)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 16)], spacing: 16) {
                        CheckupTile(
                            symbol: "sparkles", title: "Cleanup", tint: .teal,
                            value: Format.bytes(model.checkupSuggestedBytes),
                            detail: "Caches, logs, build data and leftovers BareMac suggests. Checked again before anything moves.",
                            module: .systemJunk
                        )
                        CheckupTile(
                            symbol: "checkmark.shield", title: "Protection", tint: .red,
                            value: model.protection.audit.value.map { $0.flagged.isEmpty ? "All clear" : "\($0.flagged.count) to look at" } ?? "—",
                            detail: "Background items checked for the signs malware and adware leave.",
                            module: .protection
                        )
                        CheckupTile(
                            symbol: "memorychip", title: "Memory", tint: .blue,
                            value: model.monitor.memory.map { MemoryView.pressureTitle($0.pressure) } ?? "—",
                            detail: model.monitor.memory.map { "\(Format.bytes($0.used)) of \(Format.bytes($0.total)) in use." } ?? "Reading…",
                            module: .memory
                        )
                        CheckupTile(
                            symbol: "trash", title: "Trash", tint: .gray,
                            value: model.trash.result.map { Format.bytes($0.total.allocatedBytes) } ?? "—",
                            detail: "Space comes back when the Trash is emptied.",
                            module: .trash
                        )
                        CheckupTile(
                            symbol: "wrench.and.screwdriver", title: "Maintenance", tint: .orange,
                            value: model.maintenance.lastRuns.values.map(\.date).max().map { "Last run \(Format.relative($0))" } ?? "Not run yet",
                            detail: "Fixed, explained tasks for common slowdowns.",
                            module: .maintenance
                        )
                        CheckupTile(
                            symbol: "internaldrive", title: "Storage", tint: .indigo,
                            value: model.disk.map { "\(Format.bytes($0.availableForImportantUsageBytes)) free" } ?? "—",
                            detail: "See what takes the space in the Space Map.",
                            module: .spaceMap
                        )
                    }
                }
                .padding(32)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            let selection = model.checked(for: .checkup)
            CleanBar(count: selection.count, bytes: selection.bytes, isEnabled: model.canClean(.checkup)) {
                model.requestClean(.checkup)
            }
            .padding(.bottom, 18)
            .padding(.top, 8)
        }
        .navigationTitle("Check-up")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.scan(.checkup) } label: { Label("Check Again", systemImage: "arrow.clockwise") }
                    .disabled(scanning)
                    .help("Check your Mac again (⌘R)")
            }
        }
        .onAppear {
            model.monitor.attach()
            model.maintenance.reload(log: model.maintenanceLog)
        }
        .onDisappear { model.monitor.detach() }
    }
}

private struct CheckupTile: View {
    @Environment(AppModel.self) private var model
    let symbol: String
    let title: String
    let tint: Color
    let value: String
    let detail: String
    let module: Module

    var body: some View {
        Button {
            model.selection = module
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol)
                        .font(.title3)
                        .foregroundStyle(tint.gradient)
                        .frame(width: 34, height: 34)
                        .glass(.rounded(10), tint: tint)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
                Text(title).font(.headline)
                Text(value)
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glass(.rounded(22), tint: tint, interactive: true)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(module.title)")
    }
}

/// BareMac's own hero: a glowing glass orb whose color follows the health score. It
/// breathes slowly, spins up while checking, and holds still with Reduce Motion.
struct HealthOrb: View {
    let score: Int
    let scanning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var colors: [Color] {
        switch score {
        case 75...: [.mint, .teal, .blue]
        case 55..<75: [.yellow, .orange, .pink]
        default: [.orange, .red, .purple]
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let side = min(size.width, size.height)
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let breathe = 1 + 0.025 * sin(t * 1.3)
                let radius = side / 2 * 0.86 * breathe

                // Outer glow.
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: side * 0.08))
                    layer.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)),
                               with: .color(colors[1].opacity(0.45)))
                }
                // Body: moving color fields inside a circle.
                let body = Path(ellipseIn: CGRect(x: center.x - radius * 0.9, y: center.y - radius * 0.9, width: radius * 1.8, height: radius * 1.8))
                context.drawLayer { layer in
                    layer.clip(to: body)
                    layer.fill(body, with: .color(colors[2].opacity(0.85)))
                    let speed = scanning ? 1.6 : 0.35
                    layer.addFilter(.blur(radius: radius * 0.25))
                    for (index, color) in colors.enumerated() {
                        let angle = t * speed + Double(index) * 2.1
                        let offset = CGPoint(x: cos(angle) * radius * 0.35, y: sin(angle * 1.2) * radius * 0.35)
                        let blob = radius * 0.95
                        layer.fill(Path(ellipseIn: CGRect(x: center.x + offset.x - blob / 2, y: center.y + offset.y - blob / 2, width: blob, height: blob)),
                                   with: .color(color))
                    }
                }
                // Glass rim and highlight.
                context.stroke(body, with: .color(.white.opacity(0.35)), lineWidth: 1.2)
                let highlight = Path(ellipseIn: CGRect(x: center.x - radius * 0.55, y: center.y - radius * 0.78, width: radius * 0.9, height: radius * 0.42))
                context.drawLayer { layer in
                    layer.addFilter(.blur(radius: radius * 0.08))
                    layer.fill(highlight, with: .color(.white.opacity(0.28)))
                }
                // Score in the middle.
                let text = Text("\(score)").font(.system(size: side * 0.24, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                context.draw(text, at: center)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Health score \(score) out of 100")
    }
}
