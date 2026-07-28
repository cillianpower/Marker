//
//  SettingsView.swift
//  Marker
//
//  Created by Cillian on 13/07/2026.
//

import SwiftUI
import AppKit

/// Settings window for Marker.
///
/// macOS 15 Settings scene has a known deadlock with VStack / Form / TabView
/// layout.  The only reliable workaround is a flat List — no nested container
/// views, no segmented pickers, no ZStack opacity tricks.
struct SettingsView: View {
    @AppStorage("windowMaterial") private var windowMaterial: String = "frosted"
    @AppStorage("backgroundOpacity") private var backgroundOpacity: Double = 0.85
    @AppStorage("config_open_external_files_in_new_tab") private var openExternalFilesInNewTab: Bool = true
    @AppStorage("config_require_external_tab_close_prompt") private var requireExternalTabClosePrompt: Bool = true
    @AppStorage("editorFontName") private var editorFontName: String = "SF Pro"
    @AppStorage("editorFontSize") private var editorFontSize: Double = 16

    private let fontFamilies = ["SF Pro", "SF Mono", "SF Pro Rounded", "New York", "Georgia", "Palatino", "Times New Roman", "Helvetica", "Helvetica Neue", "Menlo", "Monaco", "Courier"]

    var body: some View {
        List {
            // ── Appearance ──
            Section {
                Picker("Window material", selection: $windowMaterial) {
                    Text("Frosted (blur)").tag("frosted")
                    Text("Glass").tag("glass")
                    Text("Opaque").tag("opaque")
                }

                if windowMaterial == "glass" {
                    HStack {
                        Text("Opacity")
                        Slider(value: $backgroundOpacity, in: 0...1, step: 0.05)
                        Text("\(Int(backgroundOpacity * 100))%")
                            .foregroundStyle(.secondary)
                            .frame(width: 32, alignment: .trailing)
                    }
                }
            } header: {
                Text("Appearance")
            }

            // ── Editor ──
            Section {
                Picker("Font family", selection: $editorFontName) {
                    ForEach(fontFamilies, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }

                Picker("Font size", selection: Binding(
                    get: { Int(editorFontSize) },
                    set: { editorFontSize = Double($0) }
                )) {
                    ForEach(Array(10...32), id: \.self) { size in
                        Text("\(size) pt").tag(size)
                    }
                }
            } header: {
                Text("Editor")
            }

            // ── Files ──
            Section {
                Toggle("Open external files in a new tab",
                       isOn: $openExternalFilesInNewTab)

                Toggle("Confirm before closing external tabs",
                       isOn: $requireExternalTabClosePrompt)
            } header: {
                Text("Files")
            }
        }
        .listStyle(.sidebar)
    }
}

#Preview("Settings") {
    SettingsView()
}
