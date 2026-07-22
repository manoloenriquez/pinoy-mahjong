import Testing
import MahjongCore
@testable import PinoyMahjong

@MainActor
@Suite("SeatNames.shortName truncation")
struct SeatNamesTests {
    @Test("Under and at the cap are returned unchanged")
    func withinCap() {
        SeatNames.configure(localSeat: .east, names: [.east: "Marlon", .south: "1234567890"])
        #expect(SeatNames.shortName(for: .east, max: 10) == "Marlon")      // 6 < 10
        #expect(SeatNames.shortName(for: .south, max: 10) == "1234567890") // exactly 10
    }

    @Test("Over the cap yields prefix + ellipsis")
    func overCap() {
        SeatNames.configure(localSeat: .east, names: [.east: "Marlonlong", .south: "AbcdefghijK"])
        #expect(SeatNames.shortName(for: .east, max: 6) == "Marlon…")   // "Marlonlong" → 6 + …
        #expect(SeatNames.shortName(for: .south, max: 10) == "Abcdefghij…") // 11 chars → 10 + …
    }

    @Test("Missing seat falls back to the placeholder")
    func missingSeat() {
        SeatNames.configure(localSeat: .east, names: [.east: "You"])
        #expect(SeatNames.shortName(for: .north) == "—")
    }
}
