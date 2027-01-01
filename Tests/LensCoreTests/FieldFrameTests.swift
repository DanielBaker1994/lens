import CoreGraphics
import Testing
@testable import LensCore

struct FieldFrameTests {
    @Test func clipsFieldToScrollAreaAndWindow() {
        let field = CGRect(x: 100, y: 200, width: 600, height: 300)
        let doc = CGRect(x: 100, y: -500, width: 600, height: 2000)   // NSTextView scrolled: frame is the whole document
        let clip = CGRect(x: 100, y: 200, width: 600, height: 300)
        #expect(FieldFrame.visible(field: doc, scrollArea: clip, window: nil) == clip)
        #expect(FieldFrame.visible(field: doc, scrollArea: nil, window: CGRect(x: 0, y: 0, width: 300, height: 400))
            == CGRect(x: 100, y: 0, width: 200, height: 400))
        #expect(FieldFrame.visible(field: field, scrollArea: CGRect(x: 0, y: 0, width: 50, height: 50), window: nil) == nil)
    }
}
