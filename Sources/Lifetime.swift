import AppKit
import Foundation

final class Lifetime {
    private let session: SecuritySessionId
    private let keep: Bool
    private let started = ContinuousClock.now
    private let awake = SuspendingClock.now
    private var observers: [(NotificationCenter,NSObjectProtocol)] = []

    init(keep: Bool) throws {
        session = try Peer.localSession()
        self.keep = keep
        let space = NSWorkspace.shared.notificationCenter
        watch(space, NSWorkspace.willPowerOffNotification)
        if !keep {
            watch(space, NSWorkspace.sessionDidResignActiveNotification)
            watch(space, NSWorkspace.willSleepNotification)
            watch(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"))
        }
    }

    private func watch(_ center: NotificationCenter, _ name: Notification.Name) {
        let observer = center.addObserver(forName: name, object: nil, queue: nil) { _ in _exit(0) }
        observers.append((center, observer))
    }

    static func slept(elapsed: Duration, running: Duration) -> Bool {
        // Continuous time includes sleep. Tolerate jitter between clock reads.
        elapsed - running > .milliseconds(250)
    }

    func active() -> Bool {
        if !keep && Self.slept(elapsed: started.duration(to: .now),
                               running: awake.duration(to: .now)) { return false }
        // Recheck at request time, including immediately after wake.
        var current: SecuritySessionId = 0
        guard SessionGetInfo(session, &current, nil) == 0, current == session else { return false }
        #if FIXTURE && !LIVE_DESKTOP
        return keep || !FileManager.default.fileExists(atPath: Runtime.root + "/.screen-locked")
        #else
        guard let state = CGSessionCopyCurrentDictionary() as? [String:Any],
              (state["kCGSSessionAuditIDKey"] as? NSNumber)?.uint32Value == session,
              state["kCGSessionLoginDoneKey"] as? Bool == true else { return false }
        return keep || (state["kCGSSessionOnConsoleKey"] as? Bool == true
            && state["CGSSessionScreenIsLocked"] as? Bool != true)
        #endif
    }

    deinit { for (center, observer) in observers { center.removeObserver(observer) } }
}
