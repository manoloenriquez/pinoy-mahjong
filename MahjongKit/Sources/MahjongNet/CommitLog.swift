import MahjongCore

/// Orders incoming commits by sequence number and detects loss. MC's
/// `.reliable` mode is already ordered per peer, so buffering is a
/// belt-and-braces guard; its real job is making "apply strictly in order"
/// and "a gap means we need a resync" explicit and testable.
public struct CommitLog: Sendable, Equatable {
    /// One committed step: either a normal in-game action or a hand boundary.
    public enum Step: Sendable, Equatable {
        case action(Action, checksum: String)
        case nextHand(seed: UInt64, dealer: Seat, roundWind: Seat)
    }

    public struct Entry: Sendable, Equatable {
        public let seq: Int
        public let step: Step

        public init(seq: Int, step: Step) {
            self.seq = seq
            self.step = step
        }
    }

    public enum Ingest: Sendable, Equatable {
        /// These entries are now applicable, strictly in order.
        case ready([Entry])
        /// A future entry arrived early; held until the gap fills.
        case buffered
        /// At or below the applied watermark — already seen, ignore.
        case duplicate
    }

    /// The next sequence number expected for immediate application.
    public private(set) var nextSeq: Int
    private var pending: [Int: Entry] = [:]

    public init(nextSeq: Int = 0) {
        self.nextSeq = nextSeq
    }

    /// True whenever entries are stranded ahead of a hole. With an ordered
    /// transport this means a commit was lost — time to request a resync.
    public var hasGap: Bool {
        !pending.isEmpty
    }

    public mutating func ingest(_ entry: Entry) -> Ingest {
        guard entry.seq >= nextSeq else { return .duplicate }
        pending[entry.seq] = entry
        var ready: [Entry] = []
        while let next = pending.removeValue(forKey: nextSeq) {
            ready.append(next)
            nextSeq += 1
        }
        return ready.isEmpty ? .buffered : .ready(ready)
    }

    /// After a resync snapshot lands, everything buffered is stale.
    public mutating func reset(nextSeq: Int) {
        self.nextSeq = nextSeq
        pending.removeAll()
    }
}
