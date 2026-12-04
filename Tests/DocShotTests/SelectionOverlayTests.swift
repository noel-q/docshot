import Testing
import AppKit
import SwiftUI
@testable import DocShot

// The selector's window and hosting view are app-only: the hostless Xcode test bundle links no
// app binary, so this suite runs under SwiftPM only (declared in Tests/target-parity.json).
#if SWIFT_PACKAGE
@MainActor
@Suite("Selection overlay first click")
struct SelectionOverlayFirstClickTests {
    @Test("The selector takes the first click, so one press starts a drag")
    func testAcceptsFirstMouse() {
        let view = FirstMouseHostingView(rootView: Color.clear)
        #expect(view.acceptsFirstMouse(for: nil))
    }
}
#endif
