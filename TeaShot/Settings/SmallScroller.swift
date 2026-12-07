import SwiftUI

extension View {
    /// Gives the scroll view that contains this view a small scroller; SwiftUI has no setting for it.
    func smallScroller() -> some View {
        background(SmallScroller())
    }
}

private struct SmallScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Marker() }

    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            enclosingScrollView?.verticalScroller?.controlSize = .small
        }
    }
}
