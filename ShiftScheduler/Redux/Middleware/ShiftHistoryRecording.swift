import Foundation
import OSLog

private let logger = Logger(subsystem: "com.shiftscheduler.redux", category: "ShiftHistoryRecording")

/// Records a change already made to the calendar: adds it to the change log and
/// to the end of the saved undo stack, clearing redo.
///
/// The saved stack is the one appended to, because the in-memory copy is empty
/// until Schedule has been opened. A failure is logged rather than thrown, so a
/// change that is already in the calendar is never reported as failed.
func recordHistory(
    _ entry: ChangeLogEntry,
    services: ServiceContainer,
    dispatch: Dispatcher<AppAction>
) async {
    do {
        try await services.persistenceService.addChangeLogEntry(entry)
        let saved = try await services.persistenceService.loadUndoRedoStacks()
        try await services.persistenceService.saveUndoRedoStacks(undo: saved.undo + [entry], redo: [])
        await dispatch(.schedule(.restoreUndoRedoStacks))
    } catch {
        logger.error("Failed to record shift history: \(error.localizedDescription)")
    }
    await dispatch(.changeLog(.loadChangeLogEntries))
}
