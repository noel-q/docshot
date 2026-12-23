import CoreGraphics
import Foundation
import Testing
@testable import DocShot

@Suite("Mark style")
struct MarkStyleTests {
    @Test("Options that would do nothing are greyed out, where they are")
    func greyedOptions() {
        func off(_ shape: ShapeFill) -> [MarkOption] {
            var style = MarkStyle()
            style.shape = shape
            return MarkOption.options(for: .rectangle).filter { !$0.applies(to: .rectangle, style: style) }
        }
        #expect(off(.outline) == [.fill])
        #expect(off(.filled) == [.fill, .width, .dash])
        #expect(off(.both) == [])
        var filled = MarkStyle()
        filled.shape = .filled
        #expect(MarkOption.width.applies(to: .arrow, style: filled))
    }

    @Test("Every shape choice reads back as itself")
    func shapeRoundTrip() {
        for shape in ShapeFill.allCases {
            var style = MarkStyle()
            style.shape = shape
            #expect(style.shape == shape)
            let box = AnnotationItem.started(with: .rectangle, at: .zero, style: style)
            #expect(box?.style.shape == shape)
        }
    }

    @Test("A damaged saved style falls back one option at a time")
    func damagedStyle() throws {
        func read(_ json: String) throws -> MarkStyle {
            try JSONDecoder().decode(MarkStyle.self, from: Data(json.utf8))
        }
        #expect(try read("{}") == MarkStyle())
        let damaged = try read("""
        {"colour":"red","width":9999,"fontSize":3,"textBorder":"yes",
         "extras":{"dash":"wavy","fill":{"red":0,"green":1,"blue":0,"alpha":1},"heads":7,"bold":false}}
        """)
        var expected = MarkStyle()
        expected.width = 40
        expected.fontSize = 10
        expected.extras.fill = CodableColor(red: 0, green: 1, blue: 0)
        expected.extras.bold = false
        #expect(damaged == expected)
    }

    @Test("A style survives being saved")
    func styleRoundTrip() throws {
        var style = MarkStyle()
        style.colour = .blue
        style.shape = .both
        style.textBorderColour = .black
        style.extras.dash = .dashDot
        style.extras.heads = .open
        style.extras.stepLabels = .letters
        let data = try JSONEncoder().encode(style)
        #expect(try JSONDecoder().decode(MarkStyle.self, from: data) == style)
    }

    @Test("Steps can be lettered")
    func letters() {
        #expect([1, 26, 27, 52, 53].map { StepLabels.letters.text(for: $0) } == ["A", "Z", "AA", "AZ", "BA"])
        #expect(StepLabels.numbers.text(for: 27) == "27")
    }

    @Test("Text sizes step like a word processor's, and stop at the ends")
    func textSizes() {
        #expect(MarkStyle.nextTextSize(after: 26, larger: true) == 28)
        #expect(MarkStyle.nextTextSize(after: 28, larger: true) == 36)
        #expect(MarkStyle.nextTextSize(after: 30, larger: false) == 28)
        #expect(MarkStyle.nextTextSize(after: 120, larger: true) == 120)
        #expect(MarkStyle.nextTextSize(after: 10, larger: false) == 10)
    }

    @Test("Cmd+Shift+> and Cmd+Shift+< are the text size keys, and nothing else is")
    func textSizeKeys() {
        #expect(EditorKeyCommand.textSizeStep(characters: ">", hasCommand: true, hasShift: true) == true)
        #expect(EditorKeyCommand.textSizeStep(characters: "<", hasCommand: true, hasShift: true) == false)
        #expect(EditorKeyCommand.textSizeStep(characters: ".", hasCommand: true, hasShift: false) == nil)
        #expect(EditorKeyCommand.textSizeStep(characters: "c", hasCommand: true, hasShift: true) == nil)
    }

    @Test("Colours survive the trip through the picker, to 8 bits")
    func colours() throws {
        for hex in ["#E63333", "#000000", "#FFFFFF", "#123456", "#00FF7F", "#8040C0"] {
            let colour = try #require(CodableColor(hex: hex))
            #expect(HueShade(colour).colour.hexString == hex)
        }
        #expect(CodableColor(hex: " #ABC ")?.hexString == "#AABBCC")
        #expect(CodableColor(hex: "12345") == nil)
        #expect(CodableColor(hex: "red") == nil)
    }

    @Test("A step's label is black on light colours and white on dark ones")
    func readableInk() {
        #expect(CodableColor.yellow.readableInk == .black)
        #expect(CodableColor.red.readableInk == .white)
    }
}
