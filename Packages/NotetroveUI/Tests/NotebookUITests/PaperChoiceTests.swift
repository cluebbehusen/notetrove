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

    @Test(arguments: [PaperUnit.inches, .centimeters])
    func aLengthThatIsNotAllowedBecomesTheNearest(_ unit: PaperUnit) {
        var paper = PaperChoice()
        paper.customWidth = 1_000_000
        paper.settleWidth(in: unit)
        #expect(paper.customWidth == unit.lengths.upperBound)
        for length in [-3, .nan] {
            paper.customHeight = length
            paper.settleHeight(in: unit)
            #expect(paper.customHeight == unit.lengths.lowerBound)
        }
    }

    @Test func theOtherSideFollowsIfThePageWouldBeTooLong() {
        var paper = PaperChoice()
        paper.customWidth = 200
        paper.customHeight = 200
        paper.settleHeight(in: .inches)
        #expect(paper.customWidth == 200)
        paper.customHeight = 1000
        paper.settleHeight(in: .inches)
        #expect(paper.customWidth == 250)
        paper.customWidth = 150
        paper.settleWidth(in: .inches)
        #expect(paper.customHeight == 600)
    }

    @Test(arguments: [(0, 0), (1, 5000), (5000, 1), (.nan, .infinity)])
    func aPageHasAnAllowedSizeWhateverIsBeingTyped(_ width: Double, _ height: Double) {
        var paper = PaperChoice()
        paper.format = .custom
        paper.customWidth = width
        paper.customHeight = height
        let sides = [paper.size.width, paper.size.height].sorted()
        #expect(sides[0] >= 142 && sides[1] <= 2880)
        #expect(sides[1] <= sides[0] * 4)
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
        settings.newPaper.customWidth = .nan
        #expect(AppSettings(store).newPaper.customWidth == settings.newPaper.settled.customWidth)
        store.set(Data([1]), forKey: "newPaper")
        #expect(AppSettings(store).newPaper == PaperChoice())
    }
}
