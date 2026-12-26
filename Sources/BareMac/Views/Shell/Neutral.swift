import AppKit
import SwiftUI

/// BareMac's colours: warm neutrals from ivory to umber, with soft gold for the one thing
/// that is on or worth pressing. Ochre and clay are kept for "look at this".
enum Neutral {
    static let ivory = Color(red: 0.965, green: 0.941, blue: 0.906)
    static let sand = Color(red: 0.820, green: 0.757, blue: 0.682)
    static let stone = Color(red: 0.612, green: 0.553, blue: 0.490)
    static let taupe = Color(red: 0.431, green: 0.384, blue: 0.337)
    static let umber = Color(red: 0.130, green: 0.113, blue: 0.099)
    static let ink = Color(red: 0.070, green: 0.061, blue: 0.054)

    static let champagne = Color(red: 0.980, green: 0.905, blue: 0.765)
    static let gold = Color(red: 0.878, green: 0.729, blue: 0.494)
    /// Gold as light: a little redder, because thin gold over brown turns green.
    static let amber = Color(red: 0.945, green: 0.715, blue: 0.490)
    static let bronze = Color(red: 0.651, green: 0.486, blue: 0.298)

    /// Gold you can see through a little, lit from the top left.
    static let goldFill = LinearGradient(
        stops: [.init(color: champagne.opacity(0.94), location: 0), .init(color: gold.opacity(0.84), location: 0.48), .init(color: bronze.opacity(0.78), location: 1)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    /// The same gold for gauges and bars, solid so thin shapes stay crisp.
    static let goldLine = LinearGradient(colors: [bronze, gold, champagne], startPoint: .leading, endPoint: .trailing)

    static let ochre = Color(red: 0.855, green: 0.686, blue: 0.443)
    static let clay = Color(red: 0.824, green: 0.545, blue: 0.443)

    /// For the menu bar panel and Settings, which follow the Mac's light or dark look.
    static let accent = adaptive(dark: (0.820, 0.757, 0.682), light: (0.478, 0.412, 0.345))
    static let watch = adaptive(dark: (0.855, 0.686, 0.443), light: (0.686, 0.482, 0.208))
    static let alert = adaptive(dark: (0.824, 0.545, 0.443), light: (0.667, 0.353, 0.251))

    private static func adaptive(dark: (CGFloat, CGFloat, CGFloat), light: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

/// The window's background: one soft gradient, with the light pooled where the eye should go.
/// It glides there when you change section or go deeper.
struct NeutralBackdrop: View {
    let destination: Destination
    var stage: Stage = .hero

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let light = destination.light
        let key: UnitPoint = switch stage {
        case .hero: light.key
        case .scanning, .tidying, .done: UnitPoint(x: 0.5, y: 0.42)
        case .results: UnitPoint(x: 0.5, y: -0.02)
        case .manager: UnitPoint(x: 0.16, y: -0.06)
        }
        GeometryReader { proxy in
            let side = max(proxy.size.width, proxy.size.height)
            ZStack {
                LinearGradient(colors: [Color(red: 0.088, green: 0.077, blue: 0.069), Color(red: 0.018, green: 0.016, blue: 0.014)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if !reduceTransparency {
                    glow(Color(red: 0.80, green: 0.62, blue: 0.48), 0.19, side * 0.60).position(x: proxy.size.width * key.x, y: proxy.size.height * key.y)
                    glow(Neutral.amber, 0.12, side * 0.36).position(x: proxy.size.width * key.x, y: proxy.size.height * key.y)
                    glow(Neutral.bronze, 0.15, side * 0.50).position(x: proxy.size.width * light.fill.x, y: proxy.size.height * light.fill.y)
                    // Dark corners, like a lens.
                    RadialGradient(colors: [.clear, .black.opacity(0.42)], center: .center, startRadius: side * 0.34, endRadius: side * 0.72)
                    Grain()
                }
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 1.1), value: destination)
        .animation(reduceMotion ? nil : .smooth(duration: 1.1), value: stage)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func glow(_ color: Color, _ strength: Double, _ radius: CGFloat) -> some View {
        Circle()
            .fill(RadialGradient(
                stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(strength * 0.45), location: 0.36), .init(color: color.opacity(0), location: 1)],
                center: .center, startRadius: 0, endRadius: radius
            ))
            .frame(width: radius * 2, height: radius * 2)
    }
}

/// The same black and light for the small windows: the menu bar panel, Settings and sheets.
struct SmallBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.088, green: 0.077, blue: 0.069), Color(red: 0.022, green: 0.019, blue: 0.017)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if !reduceTransparency {
                RadialGradient(colors: [Neutral.amber.opacity(0.20), Neutral.amber.opacity(0)], center: UnitPoint(x: 0.22, y: -0.04), startRadius: 0, endRadius: 330)
                RadialGradient(colors: [Neutral.bronze.opacity(0.14), Neutral.bronze.opacity(0)], center: UnitPoint(x: 1.05, y: 0.95), startRadius: 0, endRadius: 280)
                Grain()
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A trace of film grain. Dark gradients show steps without it.
struct Grain: View {
    private static let image: CGImage? = {
        let side = 256
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for index in 0..<(side * side) {
            state ^= state << 13; state ^= state >> 7; state ^= state << 17
            let alpha = UInt8(state % 8)
            for channel in 0..<4 { pixels[index * 4 + channel] = alpha }    // white, premultiplied
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()

    var body: some View {
        if let image = Self.image { Image(decorative: image, scale: 2).resizable(resizingMode: .tile) }
    }
}

/// A ring of light around the thing that matters. Still at rest; it breathes while BareMac
/// works, so it costs nothing when nothing happens.
struct Halo: View {
    var isBreathing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var swell = 0.0

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Circle().fill(RadialGradient(
                    stops: [.init(color: Neutral.champagne.opacity(0.22), location: 0), .init(color: Neutral.amber.opacity(0.13), location: 0.45), .init(color: Neutral.amber.opacity(0), location: 1)],
                    center: .center, startRadius: 0, endRadius: side / 2))
                ring(width: side * 0.030, blur: side * 0.032, opacity: 0.50).padding(side * 0.085)
                ring(width: 1.5, blur: 0.8, opacity: 0.55).padding(side * 0.085)
            }
            .frame(width: side, height: side)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .scaleEffect(1 + 0.045 * swell)
        .opacity(0.80 + 0.20 * swell)
        .task(id: isBreathing) {
            guard isBreathing, !reduceMotion else {
                withAnimation(.smooth(duration: 0.8)) { swell = 0 }
                return
            }
            var target = 1.0
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 1.6)) { swell = target }
                target = 1 - target
                try? await Task.sleep(for: .seconds(1.6))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func ring(width: CGFloat, blur: CGFloat, opacity: Double) -> some View {
        Circle()
            .stroke(AngularGradient(colors: [Neutral.champagne.opacity(0.15), Neutral.champagne, Neutral.amber.opacity(0.35), Neutral.amber.opacity(0.10), Neutral.champagne.opacity(0.75), Neutral.champagne.opacity(0.15)],
                                    center: .center, angle: .degrees(150)), lineWidth: width)
            .blur(radius: blur)
            .opacity(opacity)
    }
}

/// See-through gold with a lit upper edge, for whatever is selected or waiting to be pressed.
struct GoldGlass: ViewModifier {
    let shape: GlassShape
    var glow = 0.0

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content.background {
            ZStack {
                if reduceTransparency { shape.shape.fill(Neutral.gold) }
                shape.shape.fill(Neutral.goldFill)
                shape.shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.34), location: 0), .init(color: .white.opacity(0.04), location: 0.46), .init(color: .clear, location: 0.6)], startPoint: .top, endPoint: .bottom))
                shape.shape.stroke(LinearGradient(colors: [.white.opacity(0.85), Neutral.champagne.opacity(0.25), Neutral.bronze.opacity(0.55)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
            }
            .shadow(color: Neutral.gold.opacity(glow), radius: 14, y: 2)
            .shadow(color: .black.opacity(0.22), radius: 5, y: 3)
        }
    }
}

extension View {
    func goldGlass(_ shape: GlassShape, glow: Double = 0.28) -> some View { modifier(GoldGlass(shape: shape, glow: glow)) }
}

// MARK: - Buttons

/// The one thing to press on a screen: a gold lens with a ring of light around it.
struct RoundButton: View {
    let title: String
    var isWorking = false
    var isEnabled = true
    var cue: Feedback.Cue = .tap
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button {
            Feedback.play(cue)
            action()
        } label: {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isWorking ? Neutral.ivory : Neutral.ink)
                .contentTransition(.opacity)
                .frame(width: 108, height: 108)
                .contentShape(Circle())
        }
        .buttonStyle(LensStyle(isWorking: isWorking, hovering: hovering && isEnabled))
        .opacity(isEnabled ? 1 : 0.35)
        .disabled(!isEnabled)
        .onHover { hovering = $0 }
    }
}

/// A band of light that crosses once when the pointer arrives.
private struct Glint: View {
    let isOn: Bool
    @State private var travel = -1.0

    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0)], startPoint: .leading, endPoint: .trailing))
            .frame(width: 34, height: 190)
            .blur(radius: 5)
            .rotationEffect(.degrees(24))
            .offset(x: travel * 110)
            .onChange(of: isOn) { _, isOn in
                travel = -1
                if isOn { withAnimation(.smooth(duration: 0.9)) { travel = 1 } }
            }
    }
}

private struct LensStyle: ButtonStyle {
    let isWorking: Bool
    let hovering: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let lit = hovering || configuration.isPressed
        configuration.label
            .background {
                ZStack {
                    if isWorking {
                        Circle().fill(LinearGradient(colors: [Neutral.taupe.opacity(0.75), Neutral.ink.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                        Circle().strokeBorder(LinearGradient(colors: [Neutral.champagne.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        WorkingRing()
                    } else {
                        Circle().fill(Neutral.goldFill)
                        // Depth: shade gathers at the foot, light bounces back off the lower rim.
                        Circle().fill(RadialGradient(colors: [.clear, Neutral.bronze.opacity(0.42)], center: UnitPoint(x: 0.5, y: 0.36), startRadius: 26, endRadius: 64))
                        Circle().fill(RadialGradient(colors: [Neutral.champagne.opacity(0.75), .clear], center: UnitPoint(x: 0.5, y: 1.02), startRadius: 0, endRadius: 40))
                        Ellipse().fill(LinearGradient(colors: [.white.opacity(0.50), .white.opacity(0)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 84, height: 50).blur(radius: 6).offset(y: -25)
                        if !reduceMotion { Glint(isOn: hovering).frame(width: 108, height: 108).clipShape(Circle()) }
                        Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.95), Neutral.champagne.opacity(0.35), Neutral.champagne.opacity(0.7)], startPoint: .top, endPoint: .bottom), lineWidth: 1.2)
                    }
                }
                .clipShape(Circle().inset(by: -10))
            }
            .background {
                ZStack {
                    Circle().stroke(Neutral.champagne.opacity(lit ? 0.55 : 0.28), lineWidth: 1).padding(lit ? -11 : -8)
                    Circle().fill(Neutral.amber.opacity(lit ? 0.55 : 0.32)).blur(radius: lit ? 34 : 28).padding(-12)
                    Circle().fill(.black.opacity(0.28)).blur(radius: 14).offset(y: 12)
                }
            }
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.945 : hovering ? 1.035 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.62), value: lit)
            .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A gold comet going round while BareMac works.
private struct WorkingRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turning = false

    var body: some View {
        ZStack {
            Circle().stroke(Neutral.ivory.opacity(0.10), lineWidth: 3)
            Circle()
                .trim(from: 0.02, to: 0.42)
                .stroke(AngularGradient(colors: [Neutral.gold.opacity(0), Neutral.gold, Neutral.champagne], center: .center, startAngle: .zero, endAngle: .degrees(151)),
                        style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .shadow(color: Neutral.gold.opacity(0.7), radius: 5)
                .rotationEffect(.degrees(turning ? 360 : 0))
        }
        .padding(-5)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) { turning = true }
        }
    }
}

/// Gold capsule, dark words.
struct GoldButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Neutral.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .goldGlass(.capsule, glow: isEnabled ? (configuration.isPressed ? 0.5 : 0.22) : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.35)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
            .answersPress(configuration.isPressed)
    }
}

/// Clear glass capsule, ivory words.
struct ClearButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .contentShape(Capsule())
            .glass(.capsule, interactive: true)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.35)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
            .answersPress(configuration.isPressed)
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 34, height: 34)
                .contentShape(Circle())
                .glass(.circle, interactive: true)
        }
        .buttonStyle(QuietStyle(scale: 0.94))
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A round tick: gold when on, an outline when off, a dash for "some".
struct TickMark: View {
    let isOn: Bool
    var isMixed = false

    var body: some View {
        let filled = isOn || isMixed
        ZStack {
            Circle().fill(Neutral.ivory.opacity(0.06))
            Circle().strokeBorder(Neutral.ivory.opacity(filled ? 0 : 0.38), lineWidth: 1.2)
            Color.clear.frame(width: 18, height: 18).goldGlass(.circle, glow: 0.35)
                .overlay { Image(systemName: isMixed ? "minus" : "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(Neutral.ink) }
                .scaleEffect(filled ? 1 : 0.4)
                .opacity(filled ? 1 : 0)
        }
        .frame(width: 18, height: 18)
        .padding(3)
        .contentShape(Circle())
        .animation(.spring(response: 0.28, dampingFraction: 0.58), value: filled)
    }
}

struct NeutralCheck: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            Feedback.play(configuration.isOn ? .off : .on)
            configuration.isOn.toggle()
        } label: { TickMark(isOn: configuration.isOn) }
            .buttonStyle(.plain)
    }
}

/// A few choices side by side, with a gold pill that slides to the chosen one. It shares
/// the width it's given evenly, so it can never run past its column.
struct Segments<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.value) { option in
                let isOn = option.value == selection
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.78)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? Neutral.ink : Neutral.ivory.opacity(0.75))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, minHeight: 25)
                        .background { if isOn { Color.clear.goldGlass(.capsule, glow: 0.2).matchedGeometryEffect(id: "pill", in: pill) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(QuietStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Capsule().fill(.black.opacity(0.22)))
        .overlay(Capsule().strokeBorder(LinearGradient(colors: [.black.opacity(0.25), Neutral.ivory.opacity(0.12)], startPoint: .top, endPoint: .bottom)))
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Neutral.ivory.opacity(0.45))
            TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 13))
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Neutral.ivory.opacity(0.45)) }
                    .buttonStyle(QuietStyle())
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 31)
        .background(Capsule().fill(.black.opacity(0.22)))
        .overlay(Capsule().strokeBorder(LinearGradient(colors: [.black.opacity(0.25), Neutral.ivory.opacity(0.12)], startPoint: .top, endPoint: .bottom)))
    }
}

extension View {
    func goldButton() -> some View { buttonStyle(GoldButtonStyle()) }
    func clearButton() -> some View { buttonStyle(ClearButtonStyle()) }
}

// MARK: - File locations

/// File locations are there for anyone who wants them, and out of the way for everyone else.
enum PathDisplay {
    static let key = "showsFileLocations"
}

/// A file's location, shown only when "Show file locations" is on.
struct PathLine: View {
    @Environment(AppModel.self) private var model
    @AppStorage(PathDisplay.key) private var isOn = false
    let path: String

    var body: some View {
        if isOn {
            Text(Format.path(path, home: model.environment.home))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(path)
        }
    }
}
