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
