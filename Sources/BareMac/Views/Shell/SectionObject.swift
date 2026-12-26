import AppKit
import ImageIO
import SwiftUI

/// The path-traced object that stands for a section. Each one was rendered from nine
/// angles (Scripts/icons3d/render.swift), so it really turns toward the pointer and sways
/// while a scan runs. At rest it draws nothing new, so it costs no processor time.
struct SectionObject: View {
    let destination: Destination
    var isScanning = false
    /// Where the pointer is, left to right, from -1 to 1.
    var pointer: Double = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frames: [CGImage] = []
    @State private var sway: Double = 0
    @State private var isLoaded = false
    /// It turns to face you as it comes into view.
    @State private var entrance = -1.0

    var body: some View {
        ZStack {
            Ellipse()
                .fill(Neutral.ink.opacity(0.55))
                .frame(width: 250, height: 30)
                .blur(radius: 20)
                .offset(y: 190)
            if !frames.isEmpty {
                Turntable(angle: reduceMotion ? 0 : (isScanning ? sway : pointer) + entrance, frames: frames)
            } else if isLoaded {
                // Only when BareMac runs without its app bundle.
                Image(systemName: destination.symbol).font(.system(size: 150, weight: .ultraLight)).foregroundStyle(Neutral.sand)
            }
        }
        .task(id: destination) {
            frames = await ObjectArt.shared.frames(for: destination)
            isLoaded = true
            withAnimation(.smooth(duration: 1.3)) { entrance = 0 }
        }
        .task(id: isScanning) {
            guard isScanning, !reduceMotion else { return }
            var side = 1.0
            while !Task.isCancelled {
                withAnimation(.easeInOut(duration: 1.7)) { sway = side }
                side = -side
                try? await Task.sleep(for: .seconds(1.7))
            }
        }
        .animation(isScanning ? nil : .smooth(duration: 0.8), value: pointer)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Shows the frame for an angle, blending neighbours so the turn has no steps.
private struct Turntable: View, Animatable {
    var angle: Double
    let frames: [CGImage]

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let position = (min(max(angle, -1), 1) + 1) / 2 * Double(frames.count - 1)
        let index = min(Int(position), max(frames.count - 2, 0))
        ZStack {
            picture(index)
            if frames.count > 1 { picture(index + 1).opacity(position - Double(index)) }
        }
    }

    private func picture(_ index: Int) -> some View {
        Image(decorative: frames[index], scale: 2).resizable().interpolation(.high).scaledToFit()
    }
}

/// Loads the rendered frames off the main thread and keeps the last two sections.
actor ObjectArt {
    static let shared = ObjectArt()
    private var cache: [(Destination, [CGImage])] = []
    private var stills: [String: CGImage] = [:]

    func frames(for destination: Destination) -> [CGImage] {
        if let found = cache.first(where: { $0.0 == destination }) { return found.1 }
        let loaded = Self.files(destination).compactMap(Self.load)
        cache.append((destination, loaded))
        if cache.count > 2 { cache.removeFirst() }
        return loaded
    }

    /// One picture for a tile: a section's middle frame, or an object made for the tile.
    func still(_ name: String) -> CGImage? {
        if let found = stills[name] { return found }
        guard let folder = Bundle.main.resourceURL?.appending(path: "Objects") else { return nil }
        let file = name.hasPrefix("tile-") ? name : name + "-04"
        let picture = Self.load(folder.appending(path: file + ".heic")).map(Self.trimmed)
        if stills.count >= 12 { stills.removeAll() }
        stills[name] = picture
        return picture
    }

    /// Cuts away the empty edges around an object.
    private static func trimmed(_ image: CGImage) -> CGImage {
        let side = 200
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue),
              let data = context.data else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let alpha = data.bindMemory(to: UInt8.self, capacity: side * side)
        var low = (x: side, y: side), high = (x: -1, y: -1)
        for y in 0..<side {
            for x in 0..<side where alpha[y * side + x] > 10 {
                low = (min(low.x, x), min(low.y, y))
                high = (max(high.x, x), max(high.y, y))
            }
        }
        guard high.x >= 0 else { return image }
        let scale = CGFloat(image.width) / CGFloat(side)
        let box = CGRect(x: CGFloat(low.x - 1) * scale, y: CGFloat(low.y - 1) * scale, width: CGFloat(high.x - low.x + 3) * scale, height: CGFloat(high.y - low.y + 3) * scale)
        return image.cropping(to: box.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))) ?? image
    }

    private static func files(_ destination: Destination) -> [URL] {
        guard let folder = Bundle.main.resourceURL?.appending(path: "Objects") else { return [] }
        return (0..<9).map { folder.appending(path: "\(destination.rawValue)-0\($0).heic") }
    }

    private static func load(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
