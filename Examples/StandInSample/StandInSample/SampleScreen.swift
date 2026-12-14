import AdMobKitCore
import SwiftUI

struct SampleScreen: View {
    @State private var status = "off"
    @State private var note = "Ads stay off until the stand-in launch flag is set."

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(status)
                .accessibilityIdentifier("StandInSample.Status")
            AdSlotBanner(
                slot: SampleComposition.banner,
                session: SampleComposition.session,
                maximumHeight: 50,
            )
            Button("Show interstitial") {
                Task { await show(SampleComposition.interstitial) }
            }
            .accessibilityIdentifier("StandInSample.Interstitial")
            Button("Show rewarded") {
                Task { await show(SampleComposition.rewarded) }
            }
            .accessibilityIdentifier("StandInSample.Rewarded")
            Text(note)
                .accessibilityIdentifier("StandInSample.Note")
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            await start()
        }
    }

    private func start() async {
        SampleComposition.configure()
        await SampleComposition.session.prepare()
        status = SampleCopy.status(SampleComposition.session.servingStatus)
    }

    private func show(_ slot: AdSlot) async {
        let loaded = await SampleComposition.session.load(slot)
        guard loaded == .loaded else {
            note = SampleCopy.load(loaded)
            return
        }
        note = SampleCopy.present(await SampleComposition.session.present(slot))
    }
}

enum SampleCopy {
    static func status(_ status: ServingStatus) -> String {
        switch status {
        case .off:
            "off"
        case .adFree:
            "ad-free"
        case .preparing:
            "preparing"
        case .denied:
            "denied"
        case .ready:
            "ready"
        }
    }

    static func load(_ outcome: AdLoadOutcome) -> String {
        switch outcome {
        case .loaded:
            "loaded"
        case .notServed(let reason):
            "not served: \(reason.rawValue)"
        }
    }

    static func present(_ outcome: AdPresentationOutcome) -> String {
        switch outcome {
        case .completed:
            "completed"
        case .rewarded(let amount):
            "rewarded \(amount)"
        case .dismissed:
            "dismissed"
        case .notServed(let reason):
            "not served: \(reason.rawValue)"
        }
    }
}
