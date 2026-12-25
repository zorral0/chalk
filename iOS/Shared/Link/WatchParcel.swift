import ChalkCore
import Foundation

/// One finished run or gym session, as the watch sends it to the phone.
enum WatchParcel: Codable, Sendable {
    case run(Run, fixes: [Fix], beats: [Beat])
    case session(GymSession)

    var id: UUID {
        switch self {
        case .run(let run, _, _): run.id
        case .session(let session): session.id
        }
    }
}

/// How the watch and the phone write to each other.
enum Wire {
    static let id = "id"
    /// Sent by the phone once something is safely in your log. Only then does the watch let go of its copy.
    static let saved = "saved"
    static let news = "news"
    /// How runs behave on the watch, after it was changed there.
    static let setup = "setup"

    /// A long run is a megabyte that mostly repeats itself, so it's squeezed before it goes over Bluetooth.
    static func pack(_ value: some Encodable) throws -> Data {
        let coder = PropertyListEncoder()
        coder.outputFormat = .binary
        return try (coder.encode(value) as NSData).compressed(using: .lzfse) as Data
    }

    static func unpack<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try PropertyListDecoder().decode(type, from: (data as NSData).decompressed(using: .lzfse) as Data)
    }
}

/// A word for each step of how hard it felt, 1 to 10. The same words the phone uses.
enum HowHard {
    static func word(_ step: Int) -> String {
        ["Very easy", "Easy", "Comfortable", "A bit of work", "Working", "Hard", "Very hard", "Really hard", "Nearly everything", "Everything"][min(10, max(1, step)) - 1]
    }
}
