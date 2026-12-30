import Foundation

@main
struct Boundaries {
    static func main() throws {
        guard try Runtime.home() != "/nonexistent" else { throw Failure("Trusted HOME environment") }
        try Peer.requireSession(100, local: 100)
        do {
            try Peer.requireSession(101, local: 100)
            throw Failure("Accepted a foreign audit session")
        } catch let error as Failure where error.description.contains("another login session") {}
        precondition(!Lifetime.slept(elapsed: .seconds(20), running: .seconds(20)))
        precondition(!Lifetime.slept(elapsed: .milliseconds(1020), running: .seconds(1)))
        precondition(Lifetime.slept(elapsed: .seconds(60), running: .seconds(10)))
        print("Account home, audit-session comparison and sleep clock checks passed")
    }
}
