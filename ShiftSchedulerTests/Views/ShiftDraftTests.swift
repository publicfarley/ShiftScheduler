import Foundation
import Testing

@testable import ShiftScheduler

@MainActor
@Suite("Shift Draft")
struct ShiftDraftTests {

    @Test("A draft made from a shift has no changes")
    func untouchedDraftHasNoChanges() {
        let shift = ScheduledShiftBuilder(notes: "Bring badge").build()

        let draft = ShiftDraft(shift: shift)

        #expect(draft.changes(from: shift).isEmpty)
        #expect(draft.hasChanges(from: shift) == false)
    }

    @Test("Edited notes produce an updateNotes change")
    func editedNotes() {
        let shift = ScheduledShiftBuilder(notes: "Old").build()
        var draft = ShiftDraft(shift: shift)

        draft.notes = "New"

        #expect(draft.changes(from: shift) == [.updateNotes("New")])
    }

    @Test("Clearing notes produces an updateNotes change with empty text")
    func clearedNotes() {
        let shift = ScheduledShiftBuilder(notes: "Old").build()
        var draft = ShiftDraft(shift: shift)

        draft.notes = ""

        #expect(draft.changes(from: shift) == [.updateNotes("")])
    }

    @Test("Nil saved notes and empty draft notes are the same")
    func nilNotesEqualsEmpty() {
        let shift = ScheduledShiftBuilder(notes: nil).build()

        #expect(ShiftDraft(shift: shift).changes(from: shift).isEmpty)
    }

    @Test("Marking sick produces a markSick change with the reason")
    func markedSick() {
        let shift = ScheduledShiftBuilder().build()
        var draft = ShiftDraft(shift: shift)

        draft.isSickDay = true
        draft.sickReason = "Flu"

        #expect(draft.changes(from: shift) == [.markSick(reason: "Flu")])
    }

    @Test("Unmarking sick produces an unmarkSick change")
    func unmarkedSick() {
        let shift = ScheduledShiftBuilder().asSickDay().build()
        var draft = ShiftDraft(shift: shift)

        draft.isSickDay = false
        draft.sickReason = nil

        #expect(draft.changes(from: shift) == [.unmarkSick])
    }

    @Test("Sick change runs before the notes change")
    func sickChangeComesFirst() {
        let shift = ScheduledShiftBuilder(notes: "Old").build()
        var draft = ShiftDraft(shift: shift)

        draft.notes = "New"
        draft.isSickDay = true
        draft.sickReason = "Flu"

        #expect(draft.changes(from: shift) == [.markSick(reason: "Flu"), .updateNotes("New")])
    }

    @Test("Reverting an edit back to the saved value leaves no changes")
    func revertedEditHasNoChanges() {
        let shift = ScheduledShiftBuilder(notes: "Old").build()
        var draft = ShiftDraft(shift: shift)

        draft.notes = "New"
        draft.notes = "Old"

        #expect(draft.hasChanges(from: shift) == false)
    }
}
