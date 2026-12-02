import Testing
import Foundation
@testable import ShiftScheduler

@Suite("ReferenceResolver")
@MainActor
struct ReferenceResolverTests {
    private static let general = LocationBuilder(name: "General", address: "1 Main St").build()
    private static let clinic = LocationBuilder(name: "Clinic", address: "2 Oak Ave").build()
    private static let day = ShiftTypeBuilder(symbol: "D", title: "Day", location: general).build()
    private static let night = ShiftTypeBuilder(symbol: "N", title: "Night", location: general).build()
    private static let types = [day, night]

    @Test("A shift type matches by UUID, title ignoring case, or symbol")
    func uniqueMatches() {
        #expect(ReferenceResolver.shiftType(Self.night.id.uuidString, in: Self.types) == .success(Self.night))
        #expect(ReferenceResolver.shiftType("night", in: Self.types) == .success(Self.night))
        #expect(ReferenceResolver.shiftType("D", in: Self.types) == .success(Self.day))
    }

    @Test("A title match wins over a symbol match")
    func titleBeforeSymbol() {
        let oddlyNamed = ShiftTypeBuilder(symbol: "Day", title: "Early", location: Self.general).build()
        #expect(ReferenceResolver.shiftType("Day", in: [oddlyNamed, Self.day]) == .success(Self.day))
    }

    @Test("Symbols match exactly, with case")
    func symbolIsCaseSensitive() {
        #expect(ReferenceResolver.shiftType("d", in: Self.types) == .failure(.notFound(reference: "d")))
    }

    @Test("Two types with the same title are ambiguous and list both")
    func ambiguousTitle() {
        let otherNight = ShiftTypeBuilder(symbol: "N2", title: "Night", location: Self.clinic).build()
        let result = ReferenceResolver.shiftType("Night", in: [Self.night, otherNight])
        #expect(result == .failure(.ambiguous(reference: "Night", candidates: [
            .init(id: Self.night.id, name: "Night"),
            .init(id: otherNight.id, name: "Night")
        ])))
    }

    @Test("An unknown reference, or a UUID nobody has, is not found")
    func notFound() {
        #expect(ReferenceResolver.shiftType("Evening", in: Self.types) == .failure(.notFound(reference: "Evening")))
        let stranger = UUID().uuidString
        #expect(ReferenceResolver.shiftType(stranger, in: Self.types) == .failure(.notFound(reference: stranger)))
    }

    @Test("A location matches by UUID or name ignoring case")
    func locations() {
        let all = [Self.general, Self.clinic]
        #expect(ReferenceResolver.location(Self.clinic.id.uuidString, in: all) == .success(Self.clinic))
        #expect(ReferenceResolver.location("GENERAL", in: all) == .success(Self.general))
        #expect(ReferenceResolver.location("Annex", in: all) == .failure(.notFound(reference: "Annex")))
    }
}
