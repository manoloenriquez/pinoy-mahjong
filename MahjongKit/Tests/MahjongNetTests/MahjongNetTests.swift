import Testing
import Foundation
import MahjongCore
@testable import MahjongNet

@Suite("MessageCodec — every message round-trips")
struct CodecTests {
    private func roundTrip(_ message: NetMessage) throws {
        let data = try MessageCodec.encode(message)
        let decoded = try MessageCodec.decode(data)
        #expect(decoded == message)
    }

    @Test("Protocol v3 gate: refuses the pre-launch v2 build and any other version")
    func versionGate() {
        // Literal values on purpose: a dynamic comparison would never catch a
        // forgotten bump after an engine rule change.
        #expect(MessageCodec.protocolVersion == 3)
        #expect(MessageCodec.isCompatible(peerVersion: 3))
        #expect(!MessageCodec.isCompatible(peerVersion: 2))
        #expect(!MessageCodec.isCompatible(peerVersion: 4))
    }

    @Test("Lobby messages round-trip")
    func lobby() throws {
        try roundTrip(.hello(displayName: "Manolo", protocolVersion: MessageCodec.protocolVersion))
        try roundTrip(.roster([
            LobbyPlayer(id: "host#1", name: "Manolo", seat: .east),
            LobbyPlayer(id: "peer#2", name: "Kap", seat: .south),
        ]))
        try roundTrip(.start(GameConfig(
            seed: 0xDEAD_BEEF,
            difficultyRaw: "hard",
            seats: [
                .east: .peer(id: "host#1", name: "Manolo"),
                .south: .peer(id: "peer#2", name: "Kap"),
                .west: .bot(name: "Nena"),
                .north: .bot(name: "Turing"),
            ]
        )))
    }

    @Test("Game messages round-trip")
    func game() throws {
        try roundTrip(.propose(action: .discard(.suited(.dots, 5)), seq: 12))
        try roundTrip(.commit(action: .respond(seat: .west, .pass), seq: 12, checksum: "abc123"))
        try roundTrip(.rejected(seq: 12, reason: "not your turn"))
        try roundTrip(.nextHand(seed: 99, dealer: .south, roundWind: .east, seq: 40))
        try roundTrip(.resyncRequest)
        try roundTrip(.seatDropped(seat: .north, name: "Kap"))
        try roundTrip(.gameEnded(reason: "host quit"))
    }

    @Test("Resync snapshot round-trips with a real GameState")
    func resyncSnapshot() throws {
        let state = GameState.newGame(seed: 42, rules: .standard)
        try roundTrip(.resync(SyncSnapshot(
            state: state,
            nextSeq: 7,
            discardLog: [NetDiscardRef(seat: .east, index: 0)],
            lastSettledDiscard: NetDiscardRef(seat: .east, index: 0),
            markers: [1, 0, 2, 0],
            handsPlayed: 3,
            dealPasses: 1
        )))
    }

    @Test("Checksum is deterministic and state-sensitive")
    func checksum() {
        let a = GameState.newGame(seed: 42, rules: .standard)
        let b = GameState.newGame(seed: 42, rules: .standard)
        let c = GameState.newGame(seed: 43, rules: .standard)
        #expect(MessageCodec.checksum(of: a) == MessageCodec.checksum(of: b))
        #expect(MessageCodec.checksum(of: a) != MessageCodec.checksum(of: c))
    }

    @Test("Checksum ignores response-map storage order but not content")
    func checksumCanonicalResponses() throws {
        let base = GameState.newGame(seed: 42, rules: .standard)
        let discard = Tile.suited(.dots, 5)
        let by = base.dealer
        let responders = Seat.allCases.filter { $0 != by }

        func withResponses(_ pairs: [(Seat, ClaimResponse)]) -> GameState {
            var state = base
            var responses: [Seat: ClaimResponse] = [:]
            for (seat, response) in pairs {
                responses[seat] = response
            }
            state.phase = .awaitingClaims(discard: discard, by: by, responses: responses)
            return state
        }

        // Same logical responses, different dictionary insertion history.
        let forward = withResponses([(responders[0], .pass), (responders[1], .pass)])
        let backward = withResponses([(responders[1], .pass), (responders[0], .pass)])
        #expect(MessageCodec.checksum(of: forward) == MessageCodec.checksum(of: backward))

        // A decode rebuilds the dictionary with fresh hash storage — this is
        // exactly what happens on the other device. The fingerprint must
        // survive the round trip (raw sorted-keys JSON of the state does not:
        // the Int-keyed map encodes as an array in iteration order).
        let data = try JSONEncoder().encode(forward)
        let decoded = try JSONDecoder().decode(GameState.self, from: data)
        #expect(MessageCodec.checksum(of: decoded) == MessageCodec.checksum(of: forward))

        // Content differences must still change the fingerprint.
        let fewer = withResponses([(responders[0], .pass)])
        #expect(MessageCodec.checksum(of: fewer) != MessageCodec.checksum(of: forward))
    }
}

@Suite("CommitLog — strict ordering and gap detection")
struct CommitLogTests {
    private func entry(_ seq: Int) -> CommitLog.Entry {
        CommitLog.Entry(seq: seq, step: .action(.draw, checksum: "c\(seq)"))
    }

    @Test("In-order entries apply immediately")
    func inOrder() {
        var log = CommitLog()
        #expect(log.ingest(entry(0)) == .ready([entry(0)]))
        #expect(log.ingest(entry(1)) == .ready([entry(1)]))
        #expect(log.nextSeq == 2)
        #expect(!log.hasGap)
    }

    @Test("Out-of-order entries buffer, then drain in order")
    func outOfOrder() {
        var log = CommitLog()
        #expect(log.ingest(entry(1)) == .buffered)
        #expect(log.ingest(entry(2)) == .buffered)
        #expect(log.hasGap)
        #expect(log.ingest(entry(0)) == .ready([entry(0), entry(1), entry(2)]))
        #expect(log.nextSeq == 3)
        #expect(!log.hasGap)
    }

    @Test("Duplicates and stale entries are ignored")
    func duplicates() {
        var log = CommitLog()
        _ = log.ingest(entry(0))
        #expect(log.ingest(entry(0)) == .duplicate)
        var replay = CommitLog(nextSeq: 5)
        #expect(replay.ingest(entry(3)) == .duplicate)
    }

    @Test("A stranded future entry keeps signalling a gap")
    func gap() {
        var log = CommitLog()
        _ = log.ingest(entry(0))
        #expect(log.ingest(entry(5)) == .buffered)
        #expect(log.hasGap)
    }

    @Test("Reset after a resync clears buffered entries")
    func reset() {
        var log = CommitLog()
        _ = log.ingest(entry(3))
        log.reset(nextSeq: 10)
        #expect(!log.hasGap)
        #expect(log.ingest(entry(9)) == .duplicate)
        #expect(log.ingest(entry(10)) == .ready([entry(10)]))
    }

    @Test("nextHand steps ride the same log")
    func nextHandStep() {
        var log = CommitLog()
        let hand = CommitLog.Entry(seq: 0, step: .nextHand(seed: 7, dealer: .south, roundWind: .east))
        #expect(log.ingest(hand) == .ready([hand]))
    }
}
