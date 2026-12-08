import AppKit

/// Synthwave's textures (DESIGN.md §12, Theme): masks at the screen's pixels over a light, so each scales the light under it
/// and leaves the page alone. Drawn on the CPU, once per size.
enum SkyTexture {
    /// Film grain: blue noise, a grain a point, softened between grains. Each grain strays from the light by up to `amount`
    /// either way, scaled into the mask so the brightest is full: the light, drawn stronger by `keeps`, stays as bright on
    /// average. A tile `Metric.grainTile` points wide, repeated.
    static func grain(scale: CGFloat, amount: Double) -> CGImage? {
        let points = Int(Metric.grainTile), pixels = Int((Metric.grainTile * scale).rounded())
        let noise = blueNoise
        return mask(width: pixels, height: pixels) { x, y in
            // Bilinear between grains, wrapping round the tile.
            let fx = (Double(x) + 0.5) / scale - 0.5, fy = (Double(y) + 0.5) / scale - 0.5
            let x0 = Int(fx.rounded(.down)), y0 = Int(fy.rounded(.down))
            let tx = fx - Double(x0), ty = fy - Double(y0)
            func at(_ x: Int, _ y: Int) -> Double { Double(noise[((y + points) % points) * points + (x + points) % points]) }
            let n = (at(x0, y0) * (1 - tx) + at(x0 + 1, y0) * tx) * (1 - ty) + (at(x0, y0 + 1) * (1 - tx) + at(x0 + 1, y0 + 1) * tx) * ty
            return (1 + amount * n) / (1 + amount)
        }
    }

    /// Scanlines: the light gathered into beams `Metric.scanPitch` points apart, one pixel column stretched across. Each
    /// beam is a soft bell (Lottes's), wider where the light is brighter (crt-geom's); between beams it keeps
    /// `1 - amount`. The light is full for a quarter of the band from its edge, then fades out.
    static func scanlines(height: Int, scale: CGFloat, amount: Double, fromFoot: Bool) -> CGImage? {
        let pitch = Double(Metric.scanPitch * scale)
        return mask(width: 1, height: height) { _, y in
            let edge = Double(fromFoot ? height - 1 - y : y)
            let along = edge / Double(max(height, 1))
            let bright = along < 0.25 ? 1 : max(0, (1 - along) / 0.75)
            // Four samples across the pixel, for its area: no moiré at any pitch.
            let lit = (0..<4).reduce(0.0) { sum, s in
                let t = (edge + (Double(s) + 0.5) / 4) / pitch
                return sum + beam(t - t.rounded(.down) - 0.5, bright)
            } / 4
            return 1 - amount * (1 - lit)
        }
    }

    /// The share of the light a texture keeps on average where the light is full: its sky is drawn that much stronger.
    static func keeps(_ texture: Look.Texture, amount: Double) -> Double {
        switch texture {
        case .none: 1
        case .grain: 1 / (1 + amount)
        case .scanlines: 1 - amount * (1 - beamAverage)
        }
    }

    /// How strong a texture is over a light drawn at `alpha`: Ink's, or weaker where the light, drawn stronger by what the
    /// texture takes, would pass full, so it stays as bright on average.
    static func amount(_ texture: Look.Texture, alpha: Double) -> Double {
        let alpha = max(alpha, 0.01)
        return switch texture {
        case .none: 0
        case .grain: min(Ink.grain, max(0, 1 / alpha - 1))
        case .scanlines: min(Ink.scanlines, max(0, (1 - alpha) / (1 - beamAverage)))
        }
    }

    /// A full beam's light, on average across its pitch.
    private static let beamAverage = (0..<64).reduce(0.0) { $0 + beam((Double($1) + 0.5) / 64 - 0.5, 1) } / 64

    /// A beam's light `d` pitches from its middle: thin in faint light, wider in full light.
    private static func beam(_ d: Double, _ bright: Double) -> Double { exp2((-14 + 9 * bright) * 4 * d * d) }

    /// A white mask `width` by `height` pixels, each one's alpha from `alpha(x, y)`, counted from the top left.
    private static func mask(width: Int, height: Int, _ alpha: (Int, Int) -> Double) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let row = ctx.bytesPerRow
        // In memory, the rows count from the top.
        for y in 0..<height {
            for x in 0..<width {
                let a = UInt8(min(255, max(0, (alpha(x, y) * 255).rounded())))
                let pixel = data + y * row + x * 4
                pixel[0] = a
                pixel[1] = a
                pixel[2] = a
                pixel[3] = a
            }
        }
        return ctx.makeImage()
    }

    /// A seamless tile of blue noise, `Metric.grainTile` samples wide, by void and cluster (Ulichney): each sample placed in
    /// the largest gap left, its rank mapped to a triangle between -1 and 1. Even grain, no clumps; the same every time.
    private static let blueNoise: [Float] = {
        let side = Int(Metric.grainTile), count = side * side
        let radius = 5, sigma: Float = 1.9
        var kernel: [Float] = []
        for dy in -radius...radius { for dx in -radius...radius { kernel.append(exp(-Float(dx * dx + dy * dy) / (2 * sigma * sigma))) } }
        // A faint white noise breaks the ties.
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        var energy = (0..<count).map { _ in
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(seed >> 40) / Float(1 << 24) * 1e-3
        }
        var noise = [Float](repeating: 0, count: count)
        energy.withUnsafeMutableBufferPointer { energy in
            for rank in 0..<count {
                var best = 0, low = Float.infinity
                for i in 0..<count where energy[i] < low {
                    low = energy[i]
                    best = i
                }
                let x = 2 * (Float(rank) + 0.5) / Float(count) - 1
                noise[best] = (x < 0 ? -1 : 1) * (1 - (1 - abs(x)).squareRoot())
                let (bx, by) = (best % side, best / side)
                var k = 0
                for dy in -radius...radius {
                    let y = (by + dy + side) % side
                    for dx in -radius...radius {
                        energy[y * side + (bx + dx + side) % side] += kernel[k]
                        k += 1
                    }
                }
                energy[best] = .infinity
            }
        }
        return noise
    }()
}
