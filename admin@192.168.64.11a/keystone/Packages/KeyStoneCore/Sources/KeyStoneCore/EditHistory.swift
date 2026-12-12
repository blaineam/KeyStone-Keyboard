// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// One keyboard-originated edit: `removed` text before the cursor was replaced by `inserted`.
public struct EditOp: Equatable, Sendable {
    public var removed: String
    public var inserted: String
    public init(removed: String = "", inserted: String = "") { self.removed = removed; self.inserted = inserted }
}

/// Undo/redo for edits made through the keyboard. iOS does not expose the host's undo stack to a
/// keyboard, so this covers what KeyStone itself typed, deleted, autocorrected or inserted.
public struct EditHistory: Sendable {
    public private(set) var undoStack: [EditOp] = []
    public private(set) var redoStack: [EditOp] = []
    public var limit = 200
    public init() {}

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    /// `coalesce` merges consecutive pure insertions (typing a word) into one undo step.
    public mutating func record(_ op: EditOp, coalesce: Bool = false) {
        redoStack.removeAll()
        if coalesce, var last = undoStack.last, last.removed.isEmpty, op.removed.isEmpty {
            last.inserted += op.inserted; undoStack[undoStack.count - 1] = last
        } else if coalesce, var last = undoStack.last, last.inserted.isEmpty, op.inserted.isEmpty {
            last.removed = op.removed + last.removed; undoStack[undoStack.count - 1] = last   // successive backspaces
        } else {
            undoStack.append(op)
            if undoStack.count > limit { undoStack.removeFirst() }
        }
    }
    /// The inverse edit to apply now: delete `inserted`, restore `removed`.
    public mutating func undo() -> EditOp? {
        guard let op = undoStack.popLast() else { return nil }
        redoStack.append(op)
        return EditOp(removed: op.inserted, inserted: op.removed)
    }
    public mutating func redo() -> EditOp? {
        guard let op = redoStack.popLast() else { return nil }
        undoStack.append(op)
        return op
    }
    public mutating func clear() { undoStack.removeAll(); redoStack.removeAll() }
}
