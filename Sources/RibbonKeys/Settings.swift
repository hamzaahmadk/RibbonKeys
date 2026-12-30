import AppKit
import SwiftUI

/// What the settings window shows. The app delegate keeps it current and does the work.
final class SettingsModel: ObservableObject {
    @Published var trusted = false
    @Published var enabled = true
    @Published var openAtLogin = false
    @Published var showIcon = true

    var setEnabled: (Bool) -> Void = { _ in }
    var setOpenAtLogin: (Bool) -> Void = { _ in }
    var setShowIcon: (Bool) -> Void = { _ in }
    var allowAccess: () -> Void = {}
    var customize: () -> Void = {}
    var reload: () -> Void = {}
    var quit: () -> Void = {}
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            if !model.trusted {
                Section {
                    LabeledContent {
                        Button("Allow…", action: model.allowAccess)
                    } label: {
                        Label("RibbonKeys needs Accessibility access to work", systemImage: "exclamationmark.triangle.fill")
                    }
                }
            }
            Section {
                Toggle("Enabled", isOn: Binding(get: { model.enabled }, set: { model.setEnabled($0) }))
                Toggle("Open at login", isOn: Binding(get: { model.openAtLogin }, set: { model.setOpenAtLogin($0) }))
                Toggle(isOn: Binding(get: { model.showIcon }, set: { model.setShowIcon($0) })) {
                    Text("Show icon in menu bar")
                    Text("When it's hidden, open RibbonKeys again from Spotlight or Finder to get back to these settings.")
                }
            }
            Section {
                LabeledContent("Shortcuts") {
                    Button("Customize…", action: model.customize)
                    Button("Reload", action: model.reload)
                }
            }
            Section {
                LabeledContent("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")") {
                    Button("Quit RibbonKeys", action: model.quit)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }
}
