//
//  WideLayout.swift
//  AlarmDM
//
//  One answer to "is there room for the wide shape", for the whole app.
//

import SwiftUI

private struct WideLayoutKey: EnvironmentKey {
    /// Nothing is wide until the shell says so. A view rendered outside the
    /// app - a preview, a snapshot - gets the phone shape, which is the one
    /// that fits anywhere.
    static let defaultValue = false
}

extension EnvironmentValues {

    /// Whether this screen has room for its wide shape: a sidebar beside the
    /// content, a card laid out as a row, actions spelled out along a row
    /// instead of hidden behind a swipe.
    ///
    /// Decided once, by RootView, from the window's real width.
    ///
    /// Every screen used to decide for itself, by asking whether the
    /// horizontal size class was `.regular`. That is a different question, and
    /// on a folding phone it is the wrong one: the inner display reports
    /// `.regular` whether the phone is flat or half shut. Half shut, each
    /// screen laid itself out for an iPad inside a column half that wide -
    /// and worse, they could disagree with the shell around them, which is how
    /// a radio card came to be an iPad-shaped row inside a phone-shaped
    /// layout.
    ///
    /// Asking here means they cannot disagree again.
    var isWideLayout: Bool {
        get { self[WideLayoutKey.self] }
        set { self[WideLayoutKey.self] = newValue }
    }
}

/// Hands its content the answer worked out from the width the content itself
/// gets.
///
/// Which is not the window's. In a split view the screens live in the detail
/// column, so a window wide enough to carry a sidebar can still leave a column
/// too narrow for a card laid out as a row - and that is exactly what a folding
/// phone does in book posture: the inner display keeps its full width, the
/// sidebar takes the left leaf, and what is left for the screen is about a
/// third of what the window reports. Asking the window there produced a card
/// three hundred points of artwork wide beside text with eighty points to live
/// in, which grew the row until the picture was a column of blue down the page.
///
/// The shell still asks about the window - whether to carry a sidebar at all is
/// the window's business. This is the other question, asked where it can be
/// answered.
struct WidthAwareLayout<Content: View>: View {

    /// Below this a screen's wide shape stops paying for itself: the radio card
    /// wants three hundred points for the drawing and still needs room for the
    /// words beside it. Chosen to leave an iPad in portrait on the wide side of
    /// the line, where it has always been.
    static var wideEnough: CGFloat { 500 }

    @State private var width: CGFloat?
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .environment(\.isWideLayout, (width ?? 0) >= Self.wideEnough)
            .background {
                GeometryReader { proxy in
                    Color.clear.onChange(of: proxy.size.width, initial: true) { _, measured in
                        width = measured
                    }
                }
            }
    }
}
