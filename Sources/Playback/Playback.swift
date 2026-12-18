import Foundation

public enum Session: Equatable, Sendable {
    case unknown, idle, occupied

    // Only a full, empty snapshot is evidence that the key is free.
    public init(snapshot: String, isAlive: (Int32) -> Bool = { _ in true }) {
        guard let event = try? JSONSerialization.jsonObject(with: Data(snapshot.utf8)) as? [String: Any],
              event["type"] as? String == "data", event["diff"] as? Bool == false,
              let payload = event["payload"] as? [String: Any] else {
            self = .unknown
            return
        }
        if let pid = payload["processIdentifier"] as? Int32, pid > 0, !isAlive(pid) {
            self = .idle
        } else {
            self = payload.isEmpty ? .idle : .occupied
        }
    }
}

public struct PlayKey {
    public enum Action { case forward, consume, launch }
    private var intercepted = false

    public init() {}

    // NX_SUBTYPE_AUX_CONTROL_BUTTON packs key, phase and repeat into data1.
    public mutating func handle(subtype: Int, data: Int, session: Session) -> Action {
        guard subtype == 8, (data >> 16) & 0xffff == 16 else { return .forward }
        switch (data >> 8) & 0xff {
        case 0x0a:
            if data & 1 != 0 { return intercepted ? .consume : .forward }
            intercepted = session == .idle
            return intercepted ? .launch : .forward
        case 0x0b:
            defer { intercepted = false }
            return intercepted ? .consume : .forward
        default:
            return .forward
        }
    }
}
