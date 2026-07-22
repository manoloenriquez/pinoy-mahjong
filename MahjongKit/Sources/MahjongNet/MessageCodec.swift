import Foundation
import CryptoKit
import MahjongCore

/// Wire encoding and state fingerprinting. JSON keeps payloads debuggable;
/// per-action messages are a few dozen bytes, so compactness doesn't matter.
public enum MessageCodec {
    /// Bumped on any wire-incompatible change. `hello` carries it; the host
    /// refuses joiners with a different version (mixed app versions would
    /// desync silently otherwise — the checksum is deterministic only within
    /// one version).
    public static let protocolVersion = 1

    public static func encode(_ message: NetMessage) throws -> Data {
        try JSONEncoder().encode(message)
    }

    public static func decode(_ data: Data) throws -> NetMessage {
        try JSONDecoder().decode(NetMessage.self, from: data)
    }

    /// Deterministic fingerprint of a game state: SHA-256 over sorted-keys
    /// JSON. Stable across devices running the same app version, which is all
    /// the desync check needs.
    public static func checksum(of state: GameState) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(state) else { return "encode-failure" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
