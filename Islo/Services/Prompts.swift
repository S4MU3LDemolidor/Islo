import Foundation

/// Keeps the open card in place while macOS asks for a permission, since answering means moving the pointer away.
enum Prompts {
    private(set) static var active = 0

    static func during<Result: Sendable>(_ work: () async -> Result) async -> Result {
        active += 1
        defer { active -= 1 }
        return await work()
    }
}
