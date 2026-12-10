import AppKit
import SwiftUI

/// Where a QR pairing is up to, shown live in the pairing window.
final class PairingModel: ObservableObject {
    enum State { case waiting, pairing, paired, failed }
    @Published var state = State.waiting
}

/// The pairing window: the QR code on a white card (scanners need the white around it), three steps, and a
/// live status line.
struct PairingView: View {
    @ObservedObject var model: PairingModel
    let qr: NSImage
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Pair over Wi-Fi").font(.system(size: 26, weight: .bold)).tracking(-0.4)
                    .accessibilityAddTraits(.isHeader)
                Text("No cable needed. Once per phone.").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            }
            .padding(.top, 34)

            Image(nsImage: qr)
                .interpolation(.none) // crisp square modules
                .resizable()
                .frame(width: 210, height: 210)
                .padding(18)
                .background(.white, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .accessibilityLabel("Pairing QR code")

            VStack(alignment: .leading, spacing: 11) {
                Tip(n: 1, text: "On the phone, open Settings ▸ Developer options ▸ Wireless debugging.")
                Tip(n: 2, text: "Tap Pair device with QR code.")
                Tip(n: 3, text: "Scan this code. Keep the phone on the same Wi-Fi as this Mac.")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(18)

            Spacer(minLength: 14)
            Status(state: model.state, retry: retry)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 22)
        .frame(width: 400, height: 640)
        .background(alignment: .topLeading) { JadeGlow() }
    }
}

private struct Status: View {
    let state: PairingModel.State
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            switch state {
            case .waiting:
                ProgressView().controlSize(.small)
                Text("Waiting for your phone…").foregroundStyle(.secondary)
            case .pairing:
                ProgressView().controlSize(.small)
                Text("Pairing…")
            case .paired:
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Brand.jade)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Paired").font(.headline)
                    Text("Your phone appears in DeskReach in a moment.").font(.caption).foregroundStyle(.secondary)
                }
            case .failed:
                Image(systemName: "exclamationmark.circle.fill").font(.title2).foregroundStyle(.orange)
                Text("Couldn't pair. Check both are on the same Wi-Fi.").font(.callout)
                Spacer()
                Button("Try again", action: retry).glassButton()
            }
            Spacer(minLength: 0)
        }
        .font(.callout.weight(.medium))
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(16)
        .animation(.easeOut(duration: 0.2), value: state)
    }
}
