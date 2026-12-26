// Copyright © 2026 Kron Kastrati
// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            PiholesPane(model: model)
                .tabItem { Label("Pi-holes", systemImage: "server.rack") }
            GeneralPane(model: model)
                .tabItem { Label("General", systemImage: "gearshape") }
        }
        .padding(16)
        .frame(width: 640, height: 430)
    }
}

private struct PiholesPane: View {
    @ObservedObject var model: AppModel
    @State private var selection: UUID?

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 0) {
                List(model.configs, selection: $selection) { c in
                    Text(c.name).tag(c.id)
                }
                .listStyle(.bordered)
                HStack(spacing: 0) {
                    Button { selection = model.addConfig().id } label: {
                        Image(systemName: "plus").frame(width: 24, height: 20)
                    }
                    Button {
                        if let id = selection { model.remove(id); selection = model.configs.first?.id }
                    } label: {
                        Image(systemName: "minus").frame(width: 24, height: 20)
                    }
                    .disabled(selection == nil)
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(.top, 4)
            }
            .frame(width: 170)

            if let id = selection, let config = model.config(id) {
                InstanceEditor(model: model, config: config).id(id)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "door.left.hand.closed").font(.system(size: 36)).foregroundStyle(.secondary)
                    Text(model.configs.isEmpty ? "Add your Pi-hole with the + button." : "Select a Pi-hole.")
                        .foregroundStyle(.secondary)
                    if model.configs.isEmpty {
                        Button("Add Pi-hole") { selection = model.addConfig().id }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { if selection == nil { selection = model.configs.first?.id } }
    }
}

private struct InstanceEditor: View {
    @ObservedObject var model: AppModel
    @State private var draft: PiholeConfig
    @State private var password: String
    @State private var savedPassword: String
    @State private var testing = false
    @State private var testResult: (ok: Bool, text: String)?

    init(model: AppModel, config: PiholeConfig) {
        self.model = model
        let pw = Keychain.read(config.id.uuidString) ?? ""
        _draft = State(initialValue: config)
        _password = State(initialValue: pw)
        _savedPassword = State(initialValue: pw)
    }

    private var dirty: Bool { draft != model.config(draft.id) || password != savedPassword }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                TextField("Name", text: $draft.name)
                TextField("Address", text: $draft.address, prompt: Text("http://pi.hole"))
                Picker("Version", selection: $draft.apiVersion) {
                    ForEach(APIVersion.allCases) { Text($0.label).tag($0) }
                }
                SecureField(draft.apiVersion == .v6 ? "Password" : "API token", text: $password)
                Toggle("Accept self-signed certificate", isOn: $draft.allowSelfSigned)
                    .disabled(!draft.address.lowercased().hasPrefix("https"))
                Text(hint).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            HStack {
                if testing {
                    ProgressView().controlSize(.small)
                } else if let r = testResult {
                    Label(r.text, systemImage: r.ok ? "checkmark.circle.fill" : "xmark.octagon.fill")
                        .foregroundStyle(r.ok ? .green : .red)
                        .lineLimit(2)
                }
                Spacer()
                Button("Test Connection") { test() }.disabled(testing)
                Button("Save") {
                    model.update(draft, password: password)
                    savedPassword = password
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!dirty)
            }
            .padding(.horizontal, 20)
        }
        .onChange(of: draft) { testResult = nil }
        .onChange(of: password) { testResult = nil }
    }

    private var hint: String {
        switch draft.apiVersion {
        case .v6:
            return "Use your web interface password. If you use two-factor authentication, create an app password under Settings → Web interface / API in the Pi-hole admin page. Leave empty if your Pi-hole has no password."
        case .v5:
            return "Find the API token under Settings → API / Web interface → Show API token in the Pi-hole admin page."
        }
    }

    private func test() {
        testing = true
        testResult = nil
        let cfg = draft, pw = password
        Task {
            defer { testing = false }
            do {
                let client = try PiholeClient(config: cfg, password: pw)
                defer { Task { await client.logout(); client.close() } }
                let state = try await client.blocking()
                let sum = try? await client.details().0
                var text = state == .enabled ? "Connected, blocking on" : "Connected, blocking paused"
                if let sum { text += " · \(sum.queries.formatted()) queries today" }
                testResult = (true, text)
            } catch {
                testResult = (false, error.localizedDescription)
            }
        }
    }
}

private struct GeneralPane: View {
    @ObservedObject var model: AppModel
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        Form {
            Picker("Check status every", selection: $model.refreshInterval) {
                Text("15 seconds").tag(15.0)
                Text("30 seconds").tag(30.0)
                Text("1 minute").tag(60.0)
                Text("5 minutes").tag(300.0)
            }
            Picker("Switching off pauses blocking", selection: $model.offDuration) {
                Text("Until switched back on").tag(0)
                Text("For 5 minutes").tag(300)
                Text("For 30 minutes").tag(1800)
                Text("For 1 hour").tag(3600)
            }
            Toggle("Open at login", isOn: Binding(
                get: { loginStatus == .enabled },
                set: { on in
                    do {
                        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        loginError = nil
                    } catch {
                        loginError = error.localizedDescription
                    }
                    loginStatus = SMAppService.mainApp.status
                }))
            if loginStatus == .requiresApproval {
                Text("Approve Pi-door in System Settings → General → Login Items.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let loginError {
                Text(loginError).font(.caption).foregroundStyle(.red)
            }
            Section {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
                Text("Stats refresh when you open the menu. Pi-door is not affiliated with the Pi-hole project.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
