import Foundation

/// Whether something is allowed is known by another part of watchOS, and its answer can take many seconds just after the watch restarts.
/// watchOS closes an app whose screen stands still for ten, so those questions are asked away from the screen.
enum Aside {
    static func ask<T: Sendable>(_ question: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { answer in DispatchQueue.global(qos: .userInitiated).async { answer.resume(returning: question()) } }
    }
}
