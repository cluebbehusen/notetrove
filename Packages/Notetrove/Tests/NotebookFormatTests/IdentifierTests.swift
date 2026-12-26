import Foundation
import NotebookFormat
import TestSupport
import Testing

@Suite struct IdentifierTests {
    @Test func readsShortIdentifiers() {
        let text = "0a1b2c3d"
        #expect(DeviceID(text)?.value == 0x0A1B_2C3D)
        #expect(StrokeID("00000001")?.description == "00000001")
    }

    @Test(arguments: ["", "1", "0a1b2c3", "0a1b2c3d4", "0A1B2C3D", "0a1b2c3g", "+a1b2c3d", "0a1b2c3é"])
    func rejectsInvalidShortIdentifiers(text: String) {
        #expect(DeviceID(text) == nil)
        #expect(StrokeID(text) == nil)
    }

    @Test func readsLongIdentifiers() {
        let text = "0f8fad5b-d9cb-469f-a165-70867728950e"
        #expect(PageID(text)?.description == text)
        #expect(NotebookID(text)?.uuid == UUID(uuidString: text))
    }

    @Test(arguments: ["", "0f8fad5b", "0F8FAD5B-D9CB-469F-A165-70867728950E", "0f8fad5bd9cb469fa16570867728950e"])
    func rejectsInvalidLongIdentifiers(text: String) {
        #expect(PageID(text) == nil)
        #expect(NotebookID(text) == nil)
    }

    @Test func newIdentifiersDiffer() {
        #expect(Set([PageID(), PageID()]).count == 2)
        #expect(Set([NotebookID(), NotebookID()]).count == 2)
    }

    @Test func sortsByText() {
        #expect([StrokeID(value: 16), StrokeID(value: 2)].sorted() == [StrokeID(value: 2), StrokeID(value: 16)])
        #expect(PageID.numbered(1) < PageID.numbered(2))
    }
}
