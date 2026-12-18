import Testing
import Playback

@Test func snapshots() {
    #expect(Session(snapshot: #"{"type":"data","diff":false,"payload":{}}"#) == .idle)
    #expect(Session(snapshot: #"{"type":"data","diff":false,"payload":{"playing":false,"bundleIdentifier":"com.apple.WebKit.GPU"}}"#) == .occupied)
    #expect(Session(snapshot: #"{"type":"data","diff":false,"payload":{"playing":true}}"#) == .occupied)
    for input in ["", "null", "{}", #"{"type":"data","diff":true,"payload":{}}"#,
                  #"{"type":"data","diff":false,"payload":null}"#] {
        #expect(Session(snapshot: input) == .unknown)
    }
}

@Test func oneLaunchPerPress() {
    var key = PlayKey()
    #expect(key.handle(subtype: 8, data: 0x100a00, session: .idle) == .launch)
    #expect(key.handle(subtype: 8, data: 0x100a01, session: .idle) == .consume)
    #expect(key.handle(subtype: 8, data: 0x100a01, session: .occupied) == .consume)
    #expect(key.handle(subtype: 8, data: 0x100b00, session: .unknown) == .consume)
    #expect(key.handle(subtype: 8, data: 0x100a00, session: .idle) == .launch)
}

@Test func systemOwnsEntirePress() {
    for session in [Session.occupied, .unknown] {
        var key = PlayKey()
        #expect(key.handle(subtype: 8, data: 0x100a00, session: session) == .forward)
        #expect(key.handle(subtype: 8, data: 0x100a01, session: .idle) == .forward)
        #expect(key.handle(subtype: 8, data: 0x100b00, session: .idle) == .forward)
    }
}

@Test func unrelatedKeys() {
    var key = PlayKey()
    #expect(key.handle(subtype: 7, data: 0x100a00, session: .idle) == .forward)
    for data in [0x110a00, 0x120a00, 0x000a00, 0x100900, 0x100b00] {
        #expect(key.handle(subtype: 8, data: data, session: .idle) == .forward)
    }
}

@Test func stalePlayer() {
    let line = #"{"type":"data","diff":false,"payload":{"processIdentifier":9876,"playing":false}}"#
    #expect(Session(snapshot: line, isAlive: { $0 == 9876 }) == .occupied)
    #expect(Session(snapshot: line, isAlive: { _ in false }) == .idle)
}

@Test func manualPlaybackHandsControlToTheSystem() {
    var key = PlayKey()
    let idle = Session(snapshot: #"{"type":"data","diff":false,"payload":{}}"#)
    for _ in 0..<2 {
        #expect(key.handle(subtype: 8, data: 0x100a00, session: idle) == .launch)
        #expect(key.handle(subtype: 8, data: 0x100b00, session: idle) == .consume)
    }

    for playing in [true, false] {
        let session = Session(snapshot: #"{"type":"data","diff":false,"payload":{"playing":\#(playing)}}"#)
        #expect(session == .occupied)
        #expect(key.handle(subtype: 8, data: 0x100a00, session: session) == .forward)
        #expect(key.handle(subtype: 8, data: 0x100b00, session: session) == .forward)
    }
}
