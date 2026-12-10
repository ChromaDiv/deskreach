import SwiftUI

/// What the connecting screen says.
final class ConnectingModel: ObservableObject {
    @Published var caption = "Connecting to"
    @Published var title = ""
    let start = Date()
}

/// Shown in the phone window until the first frame arrives, like iPhone Mirroring's: a deep, silky backdrop
/// whose folds of light drift slowly, "Connecting to" and the phone's name, with light passing through the
/// name. Driven by the clock (TimelineView), so it needs no view state.
struct ConnectingView: View {
    @ObservedObject var model: ConnectingModel

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let fade = min(1, max(0, tl.date.timeIntervalSince(model.start) / 0.8)) // text fades in
            ZStack {
                Silk(t: t)
                VStack(spacing: 6) {
                    if !model.caption.isEmpty {
                        Text(model.caption)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    ShimmerText(text: model.title, t: t)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .opacity(fade)
                .offset(y: 8 * (1 - fade))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Deep graphite with soft folds of light (a faint jade in them) that drift and sway.
private struct Silk: View {
    let t: Double

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(colors: [Color(red: 0.10, green: 0.11, blue: 0.13), Color(red: 0.03, green: 0.035, blue: 0.045)],
                               startPoint: .top, endPoint: .bottom)
                fold(color: Color(red: 0.36, green: 0.40, blue: 0.47), w: w, h: h, x: -0.25, y: -0.2, angle: -28, speed: 0.11, phase: 0, opacity: 0.8, thick: 0.18, blur: 28)
                fold(color: Color(red: 0.13, green: 0.48, blue: 0.37), w: w, h: h, x: 0.28, y: 0.14, angle: -34, speed: 0.08, phase: 2.1, opacity: 0.55, thick: 0.2, blur: 30)
                fold(color: Color(red: 0.30, green: 0.34, blue: 0.41), w: w, h: h, x: 0.02, y: 0.42, angle: -22, speed: 0.13, phase: 4.2, opacity: 0.7, thick: 0.16, blur: 26)
                fold(color: Color(red: 0.48, green: 0.52, blue: 0.58), w: w, h: h, x: 0.32, y: -0.4, angle: -40, speed: 0.07, phase: 1.3, opacity: 0.45, thick: 0.14, blur: 26)
                // light catching the silk: thin bright streaks riding along the folds
                fold(color: Color(red: 0.75, green: 0.79, blue: 0.85), w: w, h: h, x: -0.2, y: -0.13, angle: -28, speed: 0.11, phase: 0, opacity: 0.3, thick: 0.035, blur: 9)
                fold(color: Color(red: 0.55, green: 0.85, blue: 0.72), w: w, h: h, x: 0.24, y: 0.22, angle: -34, speed: 0.08, phase: 2.1, opacity: 0.22, thick: 0.03, blur: 9)
            }
            .clipped()
        }
    }

    /// A long, soft band of light, slowly drifting and turning.
    private func fold(color: Color, w: Double, h: Double, x: Double, y: Double, angle: Double, speed: Double, phase: Double,
                      opacity: Double, thick: Double, blur: Double) -> some View {
        let s = sin(t * speed + phase), c = cos(t * speed * 0.8 + phase)
        return Ellipse()
            .fill(LinearGradient(colors: [color.opacity(0), color, color.opacity(0)], startPoint: .leading, endPoint: .trailing))
            .frame(width: w * 1.6, height: h * thick)
            .rotationEffect(.degrees(angle + 6 * s))
            .offset(x: w * (x + 0.08 * c), y: h * (y + 0.05 * s))
            .blur(radius: blur)
            .opacity(opacity)
    }
}

/// The phone's name, with a band of light passing through it every few seconds.
private struct ShimmerText: View {
    let text: String
    let t: Double

    var body: some View {
        let font = Font.system(size: 26, weight: .semibold)
        let p = (t.truncatingRemainder(dividingBy: 2.6)) / 2.6 // 0…1 across the name, then again
        Text(text)
            .font(font)
            .foregroundStyle(.white.opacity(0.72))
            .overlay {
                GeometryReader { g in
                    LinearGradient(colors: [.white.opacity(0), .white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.45)
                        .offset(x: -g.size.width * 0.45 + g.size.width * 1.45 * p)
                }
                .mask(Text(text).font(font))
            }
    }
}
