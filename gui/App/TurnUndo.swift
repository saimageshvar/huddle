import Foundation

/// Undo for every change one assistant reply made, offered on the last of its rows.
extension CallModel {
    private func turnRows(_ qi: Int, _ id: UUID) -> [Int]? {
        guard let k = threads[qi].firstIndex(where: { $0.id == id }), let turn = threads[qi][k].action?.turn else { return nil }
        let rows = threads[qi].indices.filter { threads[qi][$0].action?.turn == turn && threads[qi][$0].action?.confirm == nil }
        return rows.last == k ? rows : nil
    }

    func turnUndoCount(_ qi: Int, _ id: UUID) -> Int {
        (turnRows(qi, id) ?? []).filter { threads[qi][$0].action?.undone == false }.count
    }

    /// Newest first, because each undo only restores fields nothing has changed since.
    func undoTurn(_ qi: Int, _ id: UUID) {
        for k in (turnRows(qi, id) ?? []).reversed() { undoAction(qi, threads[qi][k].id) }
    }
}
