import Foundation

/// Permission to ask the network to load one fullscreen ad.
/// Created only by the decision state. Another module cannot mint one.
public struct LoadAuthorization: Equatable, Hashable, Sendable {
    public let slot: AdSlot
    public let format: AdFormat
    public let adUnitID: String
    public let generation: UInt64

    init(slot: AdSlot, format: AdFormat, adUnitID: String, generation: UInt64) {
        self.slot = slot
        self.format = format
        self.adUnitID = adUnitID
        self.generation = generation
    }
}

/// Permission to show the fullscreen ad that a matching load already placed in inventory.
public struct PresentAuthorization: Equatable, Hashable, Sendable {
    public let slot: AdSlot
    public let format: AdFormat
    public let generation: UInt64

    init(slot: AdSlot, format: AdFormat, generation: UInt64) {
        self.slot = slot
        self.format = format
        self.generation = generation
    }
}

/// Permission for a banner view to load. Absent means the view must not create an ad view.
public struct BannerAuthorization: Equatable, Hashable, Sendable {
    public let slot: AdSlot
    public let adUnitID: String
    public let generation: UInt64

    init(slot: AdSlot, adUnitID: String, generation: UInt64) {
        self.slot = slot
        self.adUnitID = adUnitID
        self.generation = generation
    }
}
