//
//  FileExplorerView.swift
//  Marker
//
//  Created by Cillian on 09/07/2026.
//

import SwiftUI
import AppKit

/// Sidebar that lists markdown/text files in a folder tree.
struct FileExplorerView: View {
    @ObservedObject var service: FileExplorerService
    @Binding var activeTabId: String?
    /// File path of the currently active tab, used to highlight the active row.
    var activeFilePath: String?
    var openFile: (String) -> Void
    var openFileInNewTab: ((String) -> Void)?

    @State private var expandedNodeIDs: Set<String> = []
    @State private var showNewFileAlert = false
    @State private var showRenameAlert = false
    @State private var alertText = ""
    @State private var alertTargetURL: URL?

    var body: some View {
        List {
            if service.tree.isEmpty {
                emptyState
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                ForEach(service.tree) { node in
                    TreeNodeRow(
                        node: node,
                        depth: 0,
                        expandedIDs: $expandedNodeIDs,
                        activeFilePath: activeFilePath,
                        openFile: openFile,
                        openFileInNewTab: openFileInNewTab,
                        service: service,
                        onNewFile: { url in alertTargetURL = url; alertText = ""; showNewFileAlert = true },
                        onRename: { url in alertTargetURL = url; alertText = (try? url.resourceValues(forKeys: [.nameKey]).name) ?? url.lastPathComponent; showRenameAlert = true }
                    )
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            if service.rootURL != nil {
                VStack(spacing: 0) {
                    HStack {
                        Picker("Sort by", selection: $service.sortOption) {
                            ForEach(SortOption.allCases, id: \.self) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .controlSize(.small)

                        Spacer()

                        Button {
                            alertTargetURL = service.rootURL
                            alertText = ""
                            showNewFileAlert = true
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.plain)
                        .help("New File")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)

                    if let path = deepestExpandedPath(), !path.isEmpty {
                        HStack(spacing: 0) {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(.tertiary)
                            Text(path.joined(separator: "  ▸  "))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.head)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)
                    }
                }
                .background(.ultraThinMaterial)
            }
        }
        .alert("New File", isPresented: $showNewFileAlert) {
            TextField("Filename", text: $alertText)
            Button("Create") {
                guard let url = alertTargetURL else { return }
                if let fileURL = service.createFile(named: alertText, in: url) {
                    (openFileInNewTab ?? openFile)(fileURL.path)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a name for the new markdown file.")
        }
        .alert("Rename", isPresented: $showRenameAlert) {
            TextField("Name", text: $alertText)
            Button("Rename") {
                if let url = alertTargetURL {
                    service.renameItem(at: url, to: alertText)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Enter a new name.")
        }
    }

    // MARK: - Breadcrumb

    private func deepestExpandedPath() -> [String]? {
        findDeepest(in: service.tree, current: [])
    }

    private func findDeepest(in nodes: [FileNode], current: [String]) -> [String]? {
        var best: [String]? = nil
        for node in nodes where node.isDirectory && expandedNodeIDs.contains(node.id) {
            let path = current + [node.displayName]
            if let deeper = findDeepest(in: node.children ?? [], current: path) {
                if best == nil || deeper.count > best!.count { best = deeper }
            } else {
                if best == nil || path.count > best!.count { best = path }
            }
        }
        return best
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text(service.rootURL == nil
                ? "Open a directory to start"
                : "No markdown files found"
            )
            .foregroundStyle(.secondary)
            .font(.subheadline)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 40)
    }
}

// MARK: - Recursive tree row

private struct TreeNodeRow: View {
    let node: FileNode
    let depth: Int
    @Binding var expandedIDs: Set<String>
    let activeFilePath: String?
    let openFile: (String) -> Void
    var openFileInNewTab: ((String) -> Void)?
    var service: FileExplorerService
    var onNewFile: (URL) -> Void
    var onRename: (URL) -> Void

    @State private var isHovering = false

    /// True when this node *is* the active file, or (for directories)
    /// when the active file lives somewhere inside this directory.
    private var isActive: Bool {
        guard let path = activeFilePath else { return false }
        let standardPath = (path as NSString).standardizingPath
        if node.isDirectory {
            return standardPath.hasPrefix(node.id + "/")
        }
        return node.id == standardPath
    }

    var body: some View {
        if node.isDirectory {
            DisclosureGroup(
                isExpanded: Binding(
                    get: { expandedIDs.contains(node.id) },
                    set: { isExpanded in
                        if isExpanded { expandedIDs.insert(node.id) }
                        else { expandedIDs.remove(node.id) }
                    }
                ),
                content: {
                    ForEach(node.children ?? []) { child in
                        TreeNodeRow(
                            node: child,
                            depth: depth + 1,
                            expandedIDs: $expandedIDs,
                            activeFilePath: activeFilePath,
                            openFile: openFile,
                            openFileInNewTab: openFileInNewTab,
                            service: service,
                            onNewFile: onNewFile,
                            onRename: onRename
                        )
                    }
                },
                label: {
                    Text(node.displayName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 2)
                        .padding(.horizontal, 4)
                        .background(rowBackground)
                        .contentShape(Rectangle())
                        .onHover { hovering in
                            withAnimation(.easeInOut(duration: 0.1)) {
                                isHovering = hovering
                            }
                        }
                        .onTapGesture {
                            if expandedIDs.contains(node.id) {
                                expandedIDs.remove(node.id)
                            } else {
                                expandedIDs.insert(node.id)
                            }
                        }
                }
            )
            .listRowSeparator(.hidden)
            .contextMenu {
                Button("New File…") { onNewFile(node.url) }
                Divider()
                Button("Open in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([node.url])
                }
                Divider()
                Button("Rename…") { onRename(node.url) }
                Button("Delete") { service.deleteItem(at: node.url) }
            }
        } else {
            HStack(spacing: 4) {
                Text(node.displayName)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.vertical, 2)
            .padding(.leading, CGFloat(depth) * 12 + 4)
            .padding(.trailing, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(rowBackground)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.1)) {
                    isHovering = hovering
                }
            }
            .onTapGesture {
                if NSApp.currentEvent?.modifierFlags.contains(.command) == true {
                    (openFileInNewTab ?? openFile)(node.id)
                } else {
                    openFile(node.id)
                }
            }
            .listRowSeparator(.hidden)
            .contextMenu {
                Button("Open in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([node.url])
                }
                Divider()
                Button("Rename…") { onRename(node.url) }
                Button("Delete") { service.deleteItem(at: node.url) }
            }
        }
    }

    @ViewBuilder
    private var rowBackground: some View {
        if isActive {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.accentColor.opacity(0.18))
        } else if isHovering {
            RoundedRectangle(cornerRadius: 4)
                .fill(Color.primary.opacity(0.05))
        } else {
            Color.clear
        }
    }
}
