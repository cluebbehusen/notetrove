import Foundation
import NotebookEditing
import NotebookFormat
import Testing

@testable import NotebookUI

@MainActor
@Suite struct PaperChoiceTests {
    @Test func beginsWithTheUsualPaper() {
        #expect(PaperChoice(in: Locale(identifier: "en_US")).size == .letter)
        #expect(PaperChoice(in: Locale(identifier: "de_DE")).size == .a4)
    }

    @Test(arguments: PaperChoice.Format.allCases) func everyFormatCanBeChosen(_ format: PaperChoice.Format) {
        var paper = PaperChoice()
        paper.format = format
        #expect(paper.size.isAllowed)
        paper.isLandscape = true
        #expect(paper.size.isAllowed)
        #expect(paper.size.width > paper.size.height || format == .custom)
    }

    /// The format of the file has names for patterns. Each of ours needs one of them.
    @Test(arguments: PaperChoice.Pattern.allCases) func everyPatternIsPartOfTheFormat(_ pattern: PaperChoice.Pattern) {
        #expect(pattern.kind.rawValue == pattern.rawValue)
    }

    @Test func aCustomSizeIsKeptAsItWasEntered() {
        var paper = PaperChoice()
        paper.format = .custom
        paper.customWidth = 10 * PaperUnit.centimeters.points
        paper.customHeight = 15 * PaperUnit.centimeters.points
        #expect(paper.size == PaperSize(width: 283, height: 425))
        #expect((paper.customWidth / PaperUnit.centimeters.points).rounded() == 10)
    }

    @Test(arguments: [PaperUnit.inches, .centimeters]) func theNamedLimitsAreAllowed(_ unit: PaperUnit) {
        for side in [unit.sides.lowerBound, unit.sides.upperBound] {
            let length = (Double(side) * unit.points).rounded()
            #expect(PaperSize(width: length, height: length).isAllowed)
        }
    }

    @Test func theLastPaperIsRemembered() throws {
        let name = "PaperChoiceTests-\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: name))
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let settings = AppSettings(store)
        settings.newPaper.format = .a5
        settings.newPaper.isLandscape = true
        settings.newPaper.pattern = .dots
        #expect(AppSettings(store).newPaper == settings.newPaper)
        store.set(Data([1]), forKey: "newPaper")
        #expect(AppSettings(store).newPaper == PaperChoice())
    }
}
