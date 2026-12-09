//
//  TabBarView.swift
//  Marker
//
//  Created by Cillian on 09/07/2026.
//  Tab bar designed to sit in the titlebar toolbar — compact, terminal-style.
//

import SwiftUI
import UniformTypeIdentifiers

/// A compact horizontal tab bar for the titlebar toolbar.
/// Tabs are draggable to reorder and fill the available width.
struct TabBarView: View {
    let tabs: [Tab]
    @Binding var activeTabId: String?
    var closeTab: (String) -> Void
    var reorderTab: (IndexSet, Int) -> Void

    @State private var dragTargetId: String?

    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                TabItemView(
                    tab: tab,
                    isActive: tab.id == activeTabId,
                    isDropTarget: dragTargetId == tab.id,
                    closeTab: closeTab
                )
                .onTapGesture {
                    activeTabId = tab.id
                }
                .onDrag {
                    dragTargetId = nil
                    return NSItemProvider(object: tab.id as NSString)
                }
                .onDrop(
                    of: [.text],
                    delegate: TabDropDelegate(
                        tab: tab,
                        tabs: tabs,
                        dragTargetId: $dragTargetId,
                        reorder: reorderTab
                    )
                )
            }
        }
        .frame(height: 26)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}

// MARK: - Drop delegate

private struct TabDropDelegate: DropDelegate {
    let tab: Tab
    let tabs: [Tab]
    @Binding var dragTargetId: String?
    let reorder: (IndexSet, Int) -> Void

    func performDrop(info: DropInfo) -> Bool {
        dragTargetId = nil
        guard let provider = info.itemProviders(for: [.text]).first else { return false }
        provider.loadObject(ofClass: NSString.self) { reading, _ in
            guard let draggedId = reading as? String,
                  let fromIndex = tabs.firstIndex(where: { $0.id == draggedId }),
                  let toIndex = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
            DispatchQueue.main.async {
                reorder(IndexSet(integer: fromIndex), toIndex > fromIndex ? toIndex + 1 : toIndex)
            }
        }
        return true
    }

    func dropEntered(info: DropInfo) {
        withAnimation(.easeInOut(duration: 0.12)) {
            dragTargetId = tab.id
        }
    }

    func dropExited(info: DropInfo) {
        withAnimation(.easeInOut(duration: 0.12)) {
            dragTargetId = nil
        }
    }
}

// MARK: - Single tab item

/// A single terminal-style tab — compact with subtle active/hover states.
private struct TabItemView: View {
    @ObservedObject var tab: Tab
    let isActive: Bool
    let isDropTarget: Bool
    let closeTab: (String) -> Void

    @State private var isHovering: Bool = false

    private let maxWidth: CGFloat = 160
    private let minWidth: CGFloat = 56

    var body: some View {
        HStack(spacing: 2) {
            if tab.isDirty {
                Circle()
                    .fill(isActive ? Color.accentColor : .secondary.opacity(0.5))
                    .frame(width: 6, height: 6)
            }

            Text(tab.title)
                .font(.system(size: 11, weight: isActive ? .medium : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(isActive ? .primary : .secondary)

            Button {
                closeTab(tab.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 7.5, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .frame(width: 12, height: 12)
            .opacity(isHovering || isActive ? 1 : 0)
            .help("Close")
        }
        .padding(.horizontal, 7)
        .frame(minWidth: minWidth, maxWidth: maxWidth, idealHeight: 22)
        .background(
            RoundedRectangle(cornerRadius: 4)
                .fill(backgroundFill)
        )
        .padding(.horizontal, 1)
        .onHover { hovering in
            isHovering = hovering
        }
    }

    private var backgroundFill: Color {
        if isActive {
            return Color.primary.opacity(0.1)
        }
        if isDropTarget {
            return Color.accentColor.opacity(0.08)
        }
        if isHovering {
            return Color.primary.opacity(0.05)
        }
        return .clear
    }
}
