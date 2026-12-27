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
        #expect(paper.size.width > 0)
        paper.isLandscape = true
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

    @Test(arguments: [PaperUnit.inches, .centimeters]) func aLengthThatIsNotAllowedBecomesTheNearest(_ unit: PaperUnit)
    {
        var paper = PaperChoice()
        paper.format = .custom
        paper.setWidth(1000, in: unit)
        paper.setHeight(1000, in: unit)
        #expect(paper.customWidth == unit.sides.upperBound * unit.points)
        #expect(paper.customHeight == unit.sides.upperBound * unit.points)
        for length in [-3, .nan] {
            paper.setHeight(length, in: unit)
            #expect(paper.customHeight == unit.sides.lowerBound * unit.points)
        }
    }

    @Test func theOtherSideFollowsIfThePageWouldBeTooLong() {
        var paper = PaperChoice()
        paper.setWidth(10, in: .inches)
        paper.setHeight(10, in: .inches)
        paper.setWidth(2, in: .inches)
        #expect(paper.customHeight == 8 * 72)
        paper.setHeight(40, in: .inches)
        #expect(paper.customWidth == 10 * 72)
        paper.setHeight(20, in: .inches)
        #expect(paper.customWidth == 10 * 72)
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
