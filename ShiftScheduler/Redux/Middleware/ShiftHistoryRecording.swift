import Foundation
import OSLog

private let logger = Logger(subsystem: "com.shiftscheduler.redux", category: "ShiftHistoryRecording")

/// Records changes already made to the calendar, oldest first: adds each to the
/// change log and to the end of the saved undo stack, clearing redo.
///
/// The saved stack is the one appended to, because the in-memory copy is empty
/// until Schedule has been opened. A failure is logged rather than thrown, so a
/// change that is already in the calendar is never reported as failed.
func recordHistory(
    _ entries: [ChangeLogEntry],
    services: ServiceContainer,
    dispatch: Dispatcher<AppAction>
) async {
    guard !entries.isEmpty else { return }
    do {
        for entry in entries {
            try await services.persistenceService.addChangeLogEntry(entry)
        }
        let saved = try await services.persistenceService.loadUndoRedoStacks()
        try await services.persistenceService.saveUndoRedoStacks(undo: saved.undo + entries, redo: [])
        await dispatch(.schedule(.restoreUndoRedoStacks))
    } catch {
        logger.error("Failed to record shift history: \(error.localizedDescription)")
    }
    await dispatch(.changeLog(.loadChangeLogEntries))
}

/// Records a single change already made to the calendar.
func recordHistory(
    _ entry: ChangeLogEntry,
    services: ServiceContainer,
    dispatch: Dispatcher<AppAction>
) async {
    await recordHistory([entry], services: services, dispatch: dispatch)
}
