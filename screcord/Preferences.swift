import Foundation
import Observation

@Observable
final class Preferences {
    private static let store = UserDefaults.standard

    var quality = Quality(rawValue: store.string(forKey: "quality") ?? "") ?? .high {
        didSet { Self.store.set(quality.rawValue, forKey: "quality") }
    }
    var fps = store.integer(forKey: "fps") == 60 ? 60 : 30 {
        didSet { Self.store.set(fps, forKey: "fps") }
    }
    var systemAudio = store.object(forKey: "systemAudio") as? Bool ?? true {
        didSet { Self.store.set(systemAudio, forKey: "systemAudio") }
    }
    var microphone = store.bool(forKey: "microphone") {
        didSet { Self.store.set(microphone, forKey: "microphone") }
    }
    var cursor = store.object(forKey: "cursor") as? Bool ?? true {
        didSet { Self.store.set(cursor, forKey: "cursor") }
    }
    var showInMenuBar = store.bool(forKey: "showInMenuBar") {
        didSet { Self.store.set(showInMenuBar, forKey: "showInMenuBar") }
    }
    var instantStart = store.bool(forKey: "instantStart") {
        didSet { Self.store.set(instantStart, forKey: "instantStart") }
    }
    var shortcut = store.data(forKey: "shortcut").flatMap {
        try? JSONDecoder().decode(Shortcut.self, from: $0)
    } ?? .standard {
        didSet { Self.store.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") }
    }
}
