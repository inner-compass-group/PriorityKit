import Foundation
import ForemostTwoWay
import PriorityKit
import Testing

/// H35: where a picture stands in a note. Made-up words only.
@Suite struct PlaceInNoteTests {
    typealias Ref = PriorityKit.HandOffItem.FileRef
    func seen(_ note: String?, _ files: [Ref]) -> (String, [String?]) {
        let n = PriorityKit.NoteWithFiles(note: note, files: files)
        return (n.pieces.map { switch $0 { case .text(let s): s; case .file(let f): "<\(f.name ?? "")>" } }.joined(), n.under.map(\.name))
    }
    func ref(_ name: String, _ at: [Int]?) -> Ref { Ref(name: name, noteAt: at) }

    /// The mark stays in the text and counts as one; the picture is shown in its place.
    @Test func H35_aMarkInTheTextStaysAndThePictureStandsInItsPlace() {
        let note = "one \u{FFFC} two \u{FFFC}", r = seen(note, [ref("a", [4]), ref("b", [10])]); #expect(r.0 == "one <a> two <b>" && r.1.isEmpty)
        #expect(seen("x\u{FFFC}y", [ref("a", nil)]).0 == "x\u{FFFC}y", "a mark no file claims is left as it came")
        #expect(seen("x\u{FFFC}y", [ref("a", [1]), ref("b", [1])]).0 == "x<a><b>y")
    }
    /// No mark: the picture stands before the character at that place, and the place after the last one is the end.
    @Test func H35_withNoMarkThePictureStandsBeforeThatCharacter() {
        #expect(seen("one two", [ref("a", [4]), ref("b", [7]), ref("c", [0, 4, 4])]).0 == "<c>one <a><c>two<b>")
        #expect(seen("e\u{301}\r\n\u{1F469}\u{1F3FD}z", [ref("a", [4])]).0.unicodeScalars.elementsEqual("e\u{301}\r\n<a>\u{1F469}\u{1F3FD}z".unicodeScalars), "counted in Unicode scalars: 2 for the accent, 2 for the line end")
    }
    @Test func H35_anOddPlaceNeverLosesAFile() throws {
        for at in [[4], [-1], [Int.max], [Int.min], []] { let r = seen("abc", [ref("a", at)]); #expect(r.0 == "abc" && r.1 == ["a"], "\(at)") }
        #expect(seen("abc", [ref("a", [99, 1])]) == ("a<a>bc", []), "one good place is enough"); #expect(seen(nil, [ref("a", [0])]) == ("", ["a"])); #expect(seen("", [ref("a", [0])]) == ("", ["a"]))
        for odd in ["7", #""x""#, "null", "{}", #"[1,"x",2.5,null]"#, "[99999999999999999999999]"] {
            let f = try JSONDecoder().decode(Ref.self, from: Data(#"{"name":"a","bytes":3,"noteAt":\#(odd)}"#.utf8)); #expect(f.name == "a" && f.bytes == 3, "\(odd)")
            #expect(try JSONDecoder().decode(Ref.self, from: JSONEncoder().encode(f)) == f, "\(odd)")
        }
        var f = try JSONDecoder().decode(Ref.self, from: Data(#"{"name":"a","noteAt":[1,"x"]}"#.utf8)); f.noteAt = [2]
        #expect(try JSONDecoder().decode(Ref.self, from: JSONEncoder().encode(f)).noteAt == [2], "a new place wins over the raw word")
    }
    @Test func H35_theDetailsSayWhichFileIsInTheNote() {
        var i = PriorityKit.HandOffItem(id: "a", name: "A"); i.note = "abc"; i.files = [ref("a.png", [1]), ref("b.pdf", nil), ref("c.png", [9])]
        #expect(i.details(day: { _ in "" }).first { $0.word == "files" }?.text == "a.png (in the note), b.pdf, c.png")
    }
}
