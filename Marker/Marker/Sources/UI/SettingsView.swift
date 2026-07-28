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
/// Uses a flat Picker-based pane switcher instead of TabView — TabView inside
/// a macOS 15 `Settings` scene can deadlock during VStack/Toggle layout.
/// @AppStorage is used for all values (zero ObservableObject dependencies)
/// to avoid cross-scene subscription deadlocks with the main WindowGroup.
struct SettingsView: View {
    @AppStorage("windowMaterial") private var windowMaterial: String = "frosted"
    @AppStorage("backgroundOpacity") private var backgroundOpacity: Double = 0.85
    @AppStorage("config_open_external_files_in_new_tab") private var openExternalFilesInNewTab: Bool = true
    @AppStorage("config_require_external_tab_close_prompt") private var requireExternalTabClosePrompt: Bool = true
    @State private var selectedPane: String = "Appearance"

    private let panes = ["Appearance", "Files"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("", selection: $selectedPane) {
                ForEach(panes, id: \.self) { pane in
                    Text(pane).tag(pane)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 12)

            Divider()
                .padding(.horizontal, 20)

            if selectedPane == "Appearance" {
                appearancePane
            } else {
                filesPane
            }
        }
        .frame(width: 380, height: 200)
    }

    // MARK: - Appearance pane

    private var appearancePane: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Window Material")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Picker("", selection: $windowMaterial) {
                Text("Frosted (blur)").tag("frosted")
                Text("Glass").tag("glass")
                Text("Opaque").tag("opaque")
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()

            if windowMaterial == "glass" {
                HStack {
                    Text("Opacity")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Slider(value: $backgroundOpacity, in: 0...1, step: 0.05)
                    Text("\(Int(backgroundOpacity * 100))%")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .frame(width: 32, alignment: .trailing)
                }
            }

            Spacer()

            HStack {
                Text("Settings apply instantly and persist between launches.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button("Reset") {
                    withAnimation {
                        windowMaterial = "frosted"
                        backgroundOpacity = 0.85
                    }
                }
                .controlSize(.small)
                .buttonStyle(.link)
                .font(.footnote)
            }
        }
        .padding(20)
    }

    // MARK: - Files pane

    private var filesPane: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Opening Files")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Toggle("Open external files in a new tab",
                   isOn: $openExternalFilesInNewTab)

            Toggle("Confirm before closing external tabs",
                   isOn: $requireExternalTabClosePrompt)

            Text("These settings can also be set in Marker's config file "
                 + "(config.toml), which takes precedence.")
                .font(.footnote)
                .foregroundStyle(.tertiary)

            Spacer()
        }
        .padding(20)
    }
}

#Preview("Settings") {
    SettingsView()
}
