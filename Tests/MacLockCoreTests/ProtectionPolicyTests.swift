import Foundation
import Testing
@testable import MacLockCore

@Suite("Protection policy")
struct ProtectionPolicyTests {
    @Test("Keeps the immutable flag only before the deadline")
    func keepsFlagOnlyBeforeDeadline() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(ProtectionPolicy.shouldKeepImmutable(deadline: now.addingTimeInterval(1), now: now))
        #expect(!ProtectionPolicy.shouldKeepImmutable(deadline: now, now: now))
        #expect(!ProtectionPolicy.shouldKeepImmutable(deadline: now.addingTimeInterval(-1), now: now))
        #expect(!ProtectionPolicy.shouldKeepImmutable(deadline: nil, now: now))
    }

    @Test("Protects only after a lock has actually started")
    func protectsOnlyStartedLocks() {
        let now = Date(timeIntervalSince1970: 5_000)
        let end = now.addingTimeInterval(120)
        #expect(
            ProtectionPolicy.enforcementDeadline(
                macDeadline: end, macPending: true,
                appDeadline: nil, appUntilStart: 0,
                torDeadline: nil, now: now
            ) == nil
        )
        #expect(
            ProtectionPolicy.enforcementDeadline(
                macDeadline: end, macPending: false,
                appDeadline: nil, appUntilStart: 0,
                torDeadline: nil, now: now
            ) == end
        )
        #expect(
            ProtectionPolicy.enforcementDeadline(
                macDeadline: nil, macPending: false,
                appDeadline: end, appUntilStart: 30,
                torDeadline: nil, now: now
            ) == nil
        )
        #expect(
            ProtectionPolicy.enforcementDeadline(
                macDeadline: nil, macPending: false,
                appDeadline: end, appUntilStart: 0,
                torDeadline: nil, now: now
            ) == end
        )
    }

    @Test("A missing or earlier request cannot clear an active deadline")
    func requestCannotClearActiveDeadline() {
        let now = Date(timeIntervalSince1970: 8_000)
        let end = now.addingTimeInterval(120)
        let later = now.addingTimeInterval(180)
        #expect(ProtectionPolicy.mergedDeadline(current: end, requested: nil, now: now) == end)
        #expect(ProtectionPolicy.mergedDeadline(current: end, requested: now.addingTimeInterval(30), now: now) == end)
        #expect(ProtectionPolicy.mergedDeadline(current: end, requested: later, now: now) == later)
        #expect(ProtectionPolicy.mergedDeadline(current: now.addingTimeInterval(-1), requested: nil, now: now) == nil)
        #expect(ProtectionPolicy.mergedDeadline(current: nil, requested: end, now: now) == end)
    }
}
