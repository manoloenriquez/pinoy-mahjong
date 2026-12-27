import Foundation
import CryptoKit
import MahjongCore

/// Wire encoding and state fingerprinting. JSON keeps payloads debuggable;
/// per-action messages are a few dozen bytes, so compactness doesn't matter.
public enum MessageCodec {
    /// Bumped on any wire-incompatible change. `hello` carries it; the host
    /// refuses joiners with a different version (mixed app versions would
    /// desync silently otherwise — the checksum is deterministic only within
    /// one version). v3 (Oct 2026): kang is illegal on an empty wall and
    /// wins score their best decomposition — v2 peers would desync.
    public static let protocolVersion = 3

    /// The host's gate for a joiner's `hello`. Exact match only: any engine
    /// rule change alters replay, so there is no "compatible older" version.
    public static func isCompatible(peerVersion: Int) -> Bool {
        peerVersion == protocolVersion
    }

    public static func encode(_ message: NetMessage) throws -> Data {
        try JSONEncoder().encode(message)
    }

    public static func decode(_ data: Data) throws -> NetMessage {
        try JSONDecoder().decode(NetMessage.self, from: data)
    }

    /// Deterministic fingerprint of a game state, fed component-wise into
    /// SHA-256 with the phase's response map serialized in fixed Seat order.
    ///
    /// Hashing the raw sorted-keys JSON of GameState is NOT stable across
    /// devices: `[Seat: ClaimResponse]` (Seat is Int-raw, not a string key)
    /// encodes as an unkeyed [key, value, …] array in Dictionary iteration
    /// order, which Swift randomizes per process. `.sortedKeys` reorders only
    /// keyed containers, so two devices could fingerprint the identical
    /// logical state differently whenever a claim window holds 2+ responses.
    public static func checksum(of state: GameState) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var hasher = SHA256()
        func feed(_ value: some Encodable) {
            // Single-element array wrapper keeps scalars valid top-level JSON.
            let data = (try? encoder.encode([value])) ?? Data("encode-failure".utf8)
            hasher.update(data: data)
            hasher.update(data: Data([0x1E])) // record separator
        }
        func feedResponses(_ responses: [Seat: ClaimResponse]) {
            for seat in Seat.allCases {
                if let response = responses[seat] {
                    feed(seat)
                    feed(response)
                }
            }
        }

        feed(state.players)
        feed(state.wall)
        feed(state.dealer)
        feed(state.roundWind)
        feed(state.turn)
        feed(state.rng)
        feed(state.seed)
        feed(state.lastTileFromWall)
        switch state.phase {
        case .readyToDraw(let seat):
            feed("readyToDraw")
            feed(seat)
        case .readyToDiscard(let seat):
            feed("readyToDiscard")
            feed(seat)
        case .awaitingClaims(let tile, let by, let responses):
            feed("awaitingClaims")
            feed(tile)
            feed(by)
            feedResponses(responses)
        case .awaitingKangRob(let tile, let by, let responses):
            feed("awaitingKangRob")
            feed(tile)
            feed(by)
            feedResponses(responses)
        case .finished(let outcome):
            feed("finished")
            feed(outcome)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
