import AppKit
import SwiftUI

/// DeskReach's brand colours (the same as its icons and the phone app).
enum Brand {
    static let indigo = Color(red: 0x6A / 255, green: 0x4D / 255, blue: 0xFF / 255)
    static let blue = Color(red: 0x3A / 255, green: 0x6B / 255, blue: 0xF5 / 255)
    static let cyan = Color(red: 0x16 / 255, green: 0xC3 / 255, blue: 0xD9 / 255)
    static let gradient = LinearGradient(colors: [indigo, blue, cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Liquid Glass on macOS 26 and later; frosted material before.
private extension View {
    @ViewBuilder func glass(_ radius: CGFloat, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: .rect(cornerRadius: radius))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        }
    }

    @ViewBuilder func glassButton() -> some View {
        if #available(macOS 26, *) { buttonStyle(.glass) } else { buttonStyle(.bordered) }
    }
}

/// The device window: which phone to show. Phones appear as they're plugged in or reachable over Wi-Fi.
struct PickerView: View {
    @ObservedObject var finder: DeviceFinder
    let connect: (Device) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header()
                .padding(.top, 30) // clear of the window buttons
            Text(finder.all.isEmpty ? "Connect a phone" : "Choose a phone")
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.top, 26)
                .padding(.bottom, 12)
            if finder.all.isEmpty {
                Searching()
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(finder.all) { d in DeviceCard(device: d) { connect(d) } }
                    }
                    .padding(2)
                }
                .scrollIndicators(.never)
            }
            Spacer(minLength: 16)
            Footer()
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 22)
        .frame(width: 420, height: 540)
        .background(alignment: .topLeading) {
            // A faint glow of the brand colours behind the header, so the glass has some colour of its own.
            ZStack {
                Circle().fill(Brand.indigo).frame(width: 260).offset(x: -70, y: -120)
                Circle().fill(Brand.cyan).frame(width: 220).offset(x: 230, y: -140)
            }
            .blur(radius: 70)
            .opacity(0.35)
            .allowsHitTesting(false)
        }
    }
}

private struct Header: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 58, height: 58)
                .shadow(color: Brand.blue.opacity(0.35), radius: 10, y: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text("DeskReach").font(.system(size: 28, weight: .bold)).tracking(-0.5)
                Text("by ChromaDiv").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
    }
}

/// One phone: a glass card that connects when clicked.
private struct DeviceCard: View {
    let device: Device
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.gradient)
                    Image(systemName: "iphone.gen3").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(device.name).font(.title3.weight(.semibold)).foregroundStyle(.primary)
                    Label(device.wireless ? "Wi-Fi" : "Cable", systemImage: device.wireless ? "wifi" : "cable.connector")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Open")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Brand.gradient, in: Capsule())
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glass(20, interactive: true)
        .accessibilityLabel("Open \(device.name) over \(device.wireless ? "Wi-Fi" : "the cable")")
    }
}

/// Nothing found yet: a softly pulsing phone, and what to do.
private struct Searching: View {
    var body: some View {
        VStack(spacing: 18) {
            // A slow pulse, driven by the clock (no view state needed).
            TimelineView(.animation) { t in
                let p = (sin(t.date.timeIntervalSinceReferenceDate * 2.2) + 1) / 2 // 0…1, about 3 s a cycle
                ZStack {
                    Circle().fill(Brand.gradient).frame(width: 96, height: 96)
                        .scaleEffect(0.9 + 0.22 * p).opacity(0.28 - 0.2 * p)
                    Circle().fill(Brand.gradient).frame(width: 60, height: 60)
                    Image(systemName: "iphone.gen3").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 100)
            Text("Looking for your phone…").font(.headline)
            VStack(alignment: .leading, spacing: 10) {
                Tip(n: 1, text: "On the phone, turn on USB debugging in Developer options.")
                Tip(n: 2, text: "Plug it into this Mac and tap Allow on the phone.")
                Tip(n: 3, text: "No cable? Pair over Wi-Fi below.")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(18)
        }
    }
}

private struct Tip: View {
    let n: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.caption.weight(.bold)).foregroundStyle(.white)
                .frame(width: 20, height: 20).background(Brand.gradient, in: Circle())
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct Footer: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if DeviceFinder.adb == nil {
                Label("DeskReach needs adb: brew install android-platform-tools", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            HStack {
                Button { pairOverWiFi() } label: {
                    Label("Pair over Wi-Fi", systemImage: "qrcode").padding(.horizontal, 4)
                }
                .controlSize(.large)
                .glassButton()
                Spacer()
                Text("Cable or Wi-Fi, switched automatically")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Wireless-debugging pairing (see QRPairing).
func pairOverWiFi() { QRPairing.show() }
