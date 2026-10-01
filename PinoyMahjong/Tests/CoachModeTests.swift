import Foundation
import Testing
import MahjongCore
@testable import PinoyMahjong

@Suite("Coach mode — stored preference and pre-launch migration")
struct CoachModeTests {
    private func defaults() -> UserDefaults {
        let name = "CoachModeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("Missing keys mean Off")
    func freshInstall() {
        #expect(CoachMode.load(from: defaults()) == .off)
    }

    @Test("Old boolean true migrates to Full, false to Off")
    func migratesBoolean() {
        let on = defaults()
        on.set(true, forKey: "coachEnabled")
        #expect(CoachMode.load(from: on) == .full)

        let off = defaults()
        off.set(false, forKey: "coachEnabled")
        #expect(CoachMode.load(from: off) == .off)
    }

    @Test("A stored mode wins over the old boolean")
    func storedModeWins() {
        let d = defaults()
        d.set(true, forKey: "coachEnabled")
        d.set("hints", forKey: CoachMode.storageKey)
        #expect(CoachMode.load(from: d) == .hints)
    }

    @Test("Every How to Play tile example parses")
    @MainActor
    func lessonTilesParse() {
        // Tile.tiles traps on bad notation; walking every block proves the
        // static lesson content is valid.
        var count = 0
        for lesson in HowToPlayContent.lessons {
            for block in lesson.blocks {
                if case .tiles(let groups, _) = block {
                    for group in groups { count += Tile.tiles(group.notation).count }
                }
            }
        }
        #expect(count > 20)
    }
}
