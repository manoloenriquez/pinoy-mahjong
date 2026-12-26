import SwiftUI

/// About and privacy. App Review expects the policy to be reachable inside
/// the app; the full text is here (mirrors docs/privacy-policy.md, change
/// both together) so it also reads with no connection.
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        let build = info?["CFBundleVersion"] as? String ?? ""
        return "Version \(version) (\(build))"
    }

    private static let policy: [(title: String, text: String)] = [
        ("The short version", "Pinoy Mahjong does not collect, store on a server, sell or share any personal data. There are no accounts, ads, analytics or trackers, and the app never connects to the internet."),
        ("What stays on your device", "Your saved game, scores, settings, the lessons you have read and the player name you type are kept only on your device. Deleting the app deletes them."),
        ("Nearby play", "If you choose Host or Join, the app uses your local network and Bluetooth to connect directly to devices near you. The name you typed (or your device's name if you left it blank) is visible to nearby devices that are looking for a table while you host or join. The moves in the game are sent, encrypted, only to the devices at your table. Other devices keep none of it after the game ends. iOS asks for your permission first, and you can turn it off at any time in Settings → Privacy & Security → Local Network."),
        ("Children", "The app collects no data from anyone, including children."),
        ("Questions", "Use the support page linked from the app's App Store listing."),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Pinoy Mahjong", value: version)
                }
                Section("Privacy policy · Effective 27 December 2026") {
                    ForEach(Self.policy, id: \.title) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.headline)
                            Text(item.text)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .navigationTitle("About & Privacy")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
