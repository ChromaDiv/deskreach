import AppKit
import SwiftUI

/// DeskReach's colours: Android on a Mac. Jade (Android's green, refined) is the one accent, used only where
/// it means something; graphite and aluminium are the Mac's materials. Same as the icons and the phone app.
enum Brand {
    static let jade = Color(red: 0x17 / 255, green: 0xC9 / 255, blue: 0x8B / 255)
    static let onJade = Color(red: 0x05 / 255, green: 0x2A / 255, blue: 0x1C / 255) // text on jade
    static let graphite = Color(red: 0x22 / 255, green: 0x25 / 255, blue: 0x2C / 255)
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
            // One soft jade glow behind the header, so the glass has a little colour of its own.
            Circle().fill(Brand.jade).frame(width: 280).offset(x: -90, y: -150)
                .blur(radius: 80)
                .opacity(0.22)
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
                .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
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
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.graphite)
                    Image(systemName: "iphone.gen3").font(.system(size: 20, weight: .semibold)).foregroundStyle(Brand.jade)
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
                    .foregroundStyle(Brand.onJade)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Brand.jade, in: Capsule())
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
                    Circle().fill(Brand.jade).frame(width: 96, height: 96)
                        .scaleEffect(0.9 + 0.22 * p).opacity(0.24 - 0.18 * p)
                    Circle().fill(Brand.graphite).frame(width: 60, height: 60)
                    Image(systemName: "iphone.gen3").font(.system(size: 26, weight: .semibold)).foregroundStyle(Brand.jade)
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
            Text("\(n)").font(.caption.weight(.bold)).foregroundStyle(Brand.onJade)
                .frame(width: 20, height: 20).background(Brand.jade, in: Circle())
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
