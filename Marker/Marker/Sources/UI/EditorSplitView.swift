//
//  EditorSplitView.swift
//  Marker
//
//  Created by Cillian on 09/07/2026.
//

import SwiftUI

/// The main editor area, optionally split into two panes.
struct EditorSplitView: View {
    @ObservedObject var primaryTabManager: TabManager
    @Binding var isSplit: Bool
    var secondaryTabManager: TabManager
    /// Closure invoked when a tab's close button is pressed. Routed from the
    /// parent so external-tab close confirmation can be enforced centrally.
    var closeTab: (Tab) -> Void = { _ in }

    var body: some View {
        if isSplit {
            HSplitView {
                EditorPaneView(tabManager: primaryTabManager, closeTab: closeTab)
                    .frame(minWidth: 200)

                EditorPaneView(tabManager: secondaryTabManager, closeTab: closeTab)
                    .frame(minWidth: 200)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            EditorPaneView(tabManager: primaryTabManager, closeTab: closeTab)
        }
    }
}
