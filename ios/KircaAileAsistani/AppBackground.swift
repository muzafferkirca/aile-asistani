import ImageIO
import SwiftUI
import UIKit

enum BackgroundMode: String, CaseIterable, Identifiable {
    case weather
    case gradient
    case image
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .weather: "Hava animasyonu"
        case .gradient: "Renk geçişi"
        case .image: "Kendi görselim"
        case .off: "Kapalı"
        }
    }
}

enum WeatherMotionKind {
    case clear, clouds, rain, snow, storm, fog, night

    static func from(code: Int, isDay: Bool) -> WeatherMotionKind {
        if !isDay { return code >= 71 && code <= 77 ? .snow : .night }
        if code == 0 { return .clear }
        if code <= 3 { return .clouds }
        if code == 45 || code == 48 { return .fog }
        if (71...77).contains(code) { return .snow }
        if code >= 95 { return .storm }
        if (51...67).contains(code) || (80...82).contains(code) { return .rain }
        return .clouds
    }
}

struct AppBackgroundLayer: View {
    @Environment(LocalAppStore.self) private var store

    var body: some View {
        let mode = BackgroundMode(rawValue: store.look.backgroundMode) ?? .weather
        Group {
            switch mode {
            case .off:
                Color(.systemBackground)
            case .gradient:
                LinearGradient(
                    colors: [
                        Color(hex: store.look.gradientTop) ?? Color(red: 0.45, green: 0.72, blue: 0.98),
                        Color(hex: store.look.gradientBottom) ?? Color(red: 0.78, green: 0.90, blue: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            case .image:
                if let data = store.customBackgroundData {
                    if AnimatedGIFView.canAnimate(data) {
                        AnimatedGIFView(data: data)
                            .scaledToFill()
                    } else if let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        fallbackWeather
                    }
                } else {
                    fallbackWeather
                }
            case .weather:
                fallbackWeather
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var fallbackWeather: some View {
        WeatherMotionBackground(weather: store.weather)
    }
}

struct WeatherMotionBackground: View {
    let weather: WeatherInfo?

    private var kind: WeatherMotionKind {
        WeatherMotionKind.from(code: weather?.code ?? 2, isDay: weather?.isDay ?? true)
    }

    var body: some View {
        let rgb = WeatherService.skyRGB(code: weather?.code ?? 2, isDay: weather?.isDay ?? true)
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let colors = rgb.map { Color(red: $0.0, green: $0.1, blue: $0.2) }
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .linearGradient(
                        Gradient(colors: colors),
                        startPoint: CGPoint(x: size.width * 0.5, y: 0),
                        endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                    )
                )
                switch kind {
                case .clear: drawSun(context: context, size: size, t: t)
                case .clouds: drawClouds(context: context, size: size, t: t, heavy: false)
                case .rain:
                    drawClouds(context: context, size: size, t: t, heavy: true)
                    drawRain(context: context, size: size, t: t, storm: false)
                case .snow:
                    drawClouds(context: context, size: size, t: t, heavy: true)
                    drawSnow(context: context, size: size, t: t)
                case .storm:
                    drawClouds(context: context, size: size, t: t, heavy: true)
                    drawRain(context: context, size: size, t: t, storm: true)
                    drawLightning(context: context, size: size, t: t)
                case .fog: drawFog(context: context, size: size, t: t)
                case .night:
                    drawStars(context: context, size: size, t: t)
                    drawClouds(context: context, size: size, t: t, heavy: false)
                }
            }
        }
    }

    private func drawSun(context: GraphicsContext, size: CGSize, t: TimeInterval) {
        let center = CGPoint(x: size.width * 0.78, y: size.height * 0.18)
        let pulse = 1.0 + 0.04 * sin(t * 1.4)
        for i in 0..<8 {
            let angle = Double(i) / 8.0 * .pi * 2 + t * 0.15
            var path = Path()
            path.move(to: center)
            path.addLine(to: CGPoint(
                x: center.x + cos(angle) * 70 * pulse,
                y: center.y + sin(angle) * 70 * pulse
            ))
            context.stroke(path, with: .color(.white.opacity(0.28)), lineWidth: 3)
        }
        context.fill(
            Path(ellipseIn: CGRect(x: center.x - 28, y: center.y - 28, width: 56, height: 56)),
            with: .color(Color(red: 1.0, green: 0.92, blue: 0.55).opacity(0.95))
        )
    }

    private func drawClouds(context: GraphicsContext, size: CGSize, t: TimeInterval, heavy: Bool) {
        let count = heavy ? 5 : 3
        for i in 0..<count {
            let speed = 18.0 + Double(i) * 7
            let x = (CGFloat(i) / CGFloat(count) * size.width + CGFloat(t * speed)).truncatingRemainder(dividingBy: size.width + 160) - 80
            let y = size.height * (0.12 + CGFloat(i) * 0.08)
            let w: CGFloat = heavy ? 140 : 110
            var cloud = Path()
            cloud.addEllipse(in: CGRect(x: x, y: y, width: w, height: w * 0.42))
            cloud.addEllipse(in: CGRect(x: x + w * 0.25, y: y - 18, width: w * 0.55, height: w * 0.4))
            cloud.addEllipse(in: CGRect(x: x + w * 0.45, y: y, width: w * 0.5, height: w * 0.38))
            context.fill(cloud, with: .color(.white.opacity(heavy ? 0.35 : 0.28)))
        }
    }

    private func drawRain(context: GraphicsContext, size: CGSize, t: TimeInterval, storm: Bool) {
        let drops = storm ? 70 : 45
        for i in 0..<drops {
            let seed = Double(i) * 12.9898
            let x = (sin(seed) * 0.5 + 0.5) * size.width
            let speed = storm ? 420.0 : 280.0
            let y = (CGFloat((t * speed + seed * 40).truncatingRemainder(dividingBy: Double(size.height + 40))) - 20)
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - 4, y: y + 14))
            context.stroke(path, with: .color(.white.opacity(0.45)), lineWidth: storm ? 1.6 : 1.2)
        }
    }

    private func drawSnow(context: GraphicsContext, size: CGSize, t: TimeInterval) {
        for i in 0..<55 {
            let seed = Double(i) * 19.17
            let xBase = (sin(seed) * 0.5 + 0.5) * size.width
            let drift = sin(t * 0.8 + seed) * 18
            let y = (CGFloat((t * 55 + seed * 30).truncatingRemainder(dividingBy: Double(size.height + 20))) - 10)
            let r = CGFloat(2 + (i % 3))
            context.fill(
                Path(ellipseIn: CGRect(x: xBase + drift - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(.white.opacity(0.75))
            )
        }
    }

    private func drawLightning(context: GraphicsContext, size: CGSize, t: TimeInterval) {
        let flash = abs(sin(t * 3.1))
        guard flash > 0.92 else { return }
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.18)))
    }

    private func drawFog(context: GraphicsContext, size: CGSize, t: TimeInterval) {
        for i in 0..<4 {
            let y = size.height * (0.25 + CGFloat(i) * 0.15)
            let x = CGFloat(sin(t * 0.2 + Double(i)) * 40)
            context.fill(
                Path(ellipseIn: CGRect(x: x - 40, y: y, width: size.width + 80, height: 70)),
                with: .color(.white.opacity(0.18))
            )
        }
    }

    private func drawStars(context: GraphicsContext, size: CGSize, t: TimeInterval) {
        for i in 0..<40 {
            let seed = Double(i) * 7.13
            let x = (sin(seed) * 0.5 + 0.5) * size.width
            let y = (cos(seed * 1.3) * 0.5 + 0.5) * size.height * 0.7
            let twinkle = 0.35 + 0.45 * abs(sin(t * 2 + seed))
            let r = CGFloat(1 + (i % 2))
            context.fill(
                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                with: .color(.white.opacity(twinkle))
            )
        }
    }
}

struct AnimatedGIFView: UIViewRepresentable {
    let data: Data

    static func canAnimate(_ data: Data) -> Bool {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return false }
        return CGImageSourceGetCount(source) > 1
    }

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.image = UIImage.animatedGIF(data: data)
        view.startAnimating()
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        uiView.image = UIImage.animatedGIF(data: data)
        uiView.startAnimating()
    }
}

extension UIImage {
    static func animatedGIF(data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return UIImage(data: data)
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return UIImage(data: data) }

        var images: [UIImage] = []
        var duration: Double = 0
        for index in 0..<count {
            guard let cg = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            let frameDuration = gifFrameDuration(source: source, index: index)
            duration += frameDuration
            images.append(UIImage(cgImage: cg))
        }
        guard !images.isEmpty else { return UIImage(data: data) }
        return UIImage.animatedImage(with: images, duration: max(duration, 0.1))
    }

    private static func gifFrameDuration(source: CGImageSource, index: Int) -> Double {
        let defaults = 0.08
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
            let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        else { return defaults }
        if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0.011 {
            return unclamped
        }
        if let delay = gif[kCGImagePropertyGIFDelayTime] as? Double, delay > 0.011 {
            return delay
        }
        return defaults
    }
}

extension Color {
    init?(hex: String) {
        var raw = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if raw.hasPrefix("#") { raw.removeFirst() }
        guard raw.count == 6, let value = UInt64(raw, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    func hexString() -> String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
        }
        var white: CGFloat = 0
        if ui.getWhite(&white, alpha: &a) {
            let v = Int(white * 255)
            return String(format: "%02X%02X%02X", v, v, v)
        }
        return "73B8FA"
    }
}

struct ClearChromeModifier: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            ZStack {
                AppBackgroundLayer()
                content
                    .scrollContentBackground(.hidden)
                    .listRowBackground(Rectangle().fill(.ultraThinMaterial))
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        } else {
            content
                .scrollContentBackground(.automatic)
                .toolbarBackground(.automatic, for: .navigationBar)
        }
    }
}

extension View {
    func clearChrome(when enabled: Bool) -> some View {
        modifier(ClearChromeModifier(enabled: enabled))
    }

    @ViewBuilder
    func appBackdrop(enabled: Bool) -> some View {
        if enabled {
            ZStack {
                AppBackgroundLayer()
                self
            }
        } else {
            self
        }
    }
}
