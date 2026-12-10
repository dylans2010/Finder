import Foundation

/// Back/forward stacks of visited folders. Entries that no longer exist are skipped.
nonisolated struct NavigationHistory: Sendable {
    private(set) var backStack: [String] = []
    private(set) var forwardStack: [String] = []

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    mutating func recordVisit(leaving current: String) {
        backStack.append(current)
        forwardStack.removeAll()
    }

    mutating func goBack(from current: String, isValid: (String) -> Bool) -> String? {
        while let previous = backStack.popLast() {
            guard isValid(previous) else { continue }
            forwardStack.append(current)
            return previous
        }
        return nil
    }

    mutating func goForward(from current: String, isValid: (String) -> Bool) -> String? {
        while let next = forwardStack.popLast() {
            guard isValid(next) else { continue }
            backStack.append(current)
            return next
        }
        return nil
    }
}
