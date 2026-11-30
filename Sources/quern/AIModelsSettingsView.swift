import SwiftUI
import AppKit

struct AIModelsSettingsView: View {
    @ObservedObject private var ai = AIConfigManager.shared
    @State private var showJSON = false
    @State private var draftRoles: [String: AIRoleConfig] = [:]
    @State private var draftBackends: [String: AIBackendConfig] = [:]
    @State private var statusNote = ""

    private var backendNames: [String] {
        Array(ai.config.backends.keys).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("AI models by job")
                        .font(.title3.weight(.semibold))
                    Text("Each feature can use a different model and backend (local Ollama or OpenAI-compatible). Edit the table or the raw JSON below. File: Application Support/Quern/ai-config.json")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Roles table
                VStack(alignment: .leading, spacing: 10) {
                    Text("Roles")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)

                    VStack(spacing: 0) {
                        ForEach(AIRole.allCases) { role in
                            roleRow(role)
                            if role != AIRole.allCases.last {
                                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                            }
                        }
                    }
                    .background(Color.primary.opacity(0.04))
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.1), lineWidth: 1))

                    HStack {
                        Button("Recommended local setup") {
                            applyRecommendedLocalPreset()
                        }
                        .buttonStyle(.borderedProminent)
                        .help("Use Qwen 2.5 7B for summaries, folder synthesis, and task extraction; Gemma 2B for titles and filing")
                        Button("Apply role table") {
                            applyRoleTable()
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Reload from disk") {
                            ai.reloadFromDisk()
                            loadDrafts()
                            statusNote = "Reloaded"
                        }
                        .buttonStyle(.bordered)
                        Spacer()
                    }
                    Text("Recommended local setup requires qwen2.5:7b and nomic-embed-text. It keeps gemma2:2b for fast titles and folder naming.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Backends (compact)
                VStack(alignment: .leading, spacing: 10) {
                    Text("Backends")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)

                    ForEach(backendNames, id: \.self) { name in
                        backendEditor(name: name)
                    }
                }

                // JSON editor
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Config JSON")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        Spacer()
                        Toggle("Show", isOn: $showJSON)
                            .toggleStyle(.switch)
                            .labelsHidden()
                    }

                    if showJSON {
                        Text("Edit freely — Save writes ai-config.json. Invalid JSON is not applied.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        TextEditor(text: $ai.jsonText)
                            .font(.system(.body, design: .monospaced))
                            .frame(minHeight: 160)
                            .frame(maxWidth: .infinity)
                            .padding(8)
                            .background(Color.black.opacity(0.25))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
                            )

                        HStack(spacing: 10) {
                            Button("Save JSON") {
                                if ai.saveJSONText() {
                                    loadDrafts()
                                    statusNote = "JSON saved"
                                } else {
                                    statusNote = "JSON error: \(ai.lastError ?? "?")"
                                }
                            }
                            .buttonStyle(.borderedProminent)

                            Button("Pretty format") {
                                if let pretty = AIConfigManager.prettyJSON(ai.config) {
                                    ai.jsonText = pretty
                                }
                            }
                            .buttonStyle(.bordered)

                            Button("Reset defaults") {
                                ai.resetToDefaults()
                                loadDrafts()
                                statusNote = "Defaults restored"
                            }
                            .buttonStyle(.bordered)

                            Button("Reveal in Finder") {
                                // Ensure file exists
                                _ = ai.saveConfig(ai.config)
                                ai.revealInFinder()
                            }
                            .buttonStyle(.bordered)

                            Spacer()
                        }

                        if let err = ai.lastError, !err.isEmpty {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        if !statusNote.isEmpty {
                            Text(statusNote)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(AIConfigManager.configFileURL.path)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { loadDrafts() }
    }

    private func loadDrafts() {
        draftRoles = ai.config.roles
        draftBackends = ai.config.backends
        if ai.jsonText.isEmpty {
            ai.jsonText = AIConfigManager.prettyJSON(ai.config) ?? ""
        }
    }

    private func applyRoleTable() {
        var c = ai.config
        for (k, v) in draftRoles {
            c.roles[k] = v
        }
        for (k, v) in draftBackends {
            c.backends[k] = v
        }
        if ai.saveConfig(c) {
            statusNote = "Roles & backends saved"
            loadDrafts()
        } else {
            statusNote = ai.lastError ?? "Save failed"
        }
    }

    private func applyRecommendedLocalPreset() {
        var c = ai.config
        let qwenRoles: [AIRole] = [.chat, .askEverything, .enhance, .folderSummarize, .taskExtract]
        for role in qwenRoles {
            c.roles[role.rawValue] = AIRoleConfig(backend: "local", model: "qwen2.5:7b")
        }
        for role in [AIRole.title, .organize] {
            c.roles[role.rawValue] = AIRoleConfig(backend: "local", model: "gemma2:2b")
        }
        c.roles[AIRole.embed.rawValue] = AIRoleConfig(backend: "local", model: "nomic-embed-text")
        if ai.saveConfig(c) {
            statusNote = "Recommended roles saved"
            loadDrafts()
        } else {
            statusNote = ai.lastError ?? "Could not save model roles"
        }
    }

    @ViewBuilder
    private func roleRow(_ role: AIRole) -> some View {
        let binding = Binding(
            get: {
                draftRoles[role.rawValue]
                    ?? ai.config.roles[role.rawValue]
                    ?? AIRoleConfig(backend: "local", model: "gemma2:2b")
            },
            set: { draftRoles[role.rawValue] = $0 }
        )
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(role.label)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                    Text(role.help)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)

                Picker("", selection: Binding(
                    get: { binding.wrappedValue.backend },
                    set: { binding.wrappedValue = AIRoleConfig(backend: $0, model: binding.wrappedValue.model) }
                )) {
                    ForEach(backendNames, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 90)

                TextField("model name", text: Binding(
                    get: { binding.wrappedValue.model },
                    set: { binding.wrappedValue = AIRoleConfig(backend: binding.wrappedValue.backend, model: $0) }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 100, maxWidth: .infinity)
            }

            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(role.label)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                    Text(role.help)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Picker("Backend", selection: Binding(
                    get: { binding.wrappedValue.backend },
                    set: { binding.wrappedValue = AIRoleConfig(backend: $0, model: binding.wrappedValue.model) }
                )) {
                    ForEach(backendNames, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                TextField("model name", text: Binding(
                    get: { binding.wrappedValue.model },
                    set: { binding.wrappedValue = AIRoleConfig(backend: binding.wrappedValue.backend, model: $0) }
                ))
                .textFieldStyle(.roundedBorder)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func backendEditor(name: String) -> some View {
        let b = draftBackends[name] ?? ai.config.backends[name] ?? AIBackendConfig(type: .ollama, baseURL: "", apiKey: nil, apiKeyEnv: nil)
        VStack(alignment: .leading, spacing: 8) {
            Text(name)
                .font(.headline)
            VStack(alignment: .leading, spacing: 8) {
                Text("Type")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("", selection: Binding(
                    get: { draftBackends[name]?.type ?? b.type },
                    set: { newType in
                        var x = draftBackends[name] ?? b
                        x.type = newType
                        draftBackends[name] = x
                    }
                )) {
                    ForEach(AIBackendConfig.AIBackendType.allCases, id: \.self) { t in
                        Text(t.label).tag(t)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity, alignment: .leading)

                Text("Base URL")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("URL", text: Binding(
                    get: { draftBackends[name]?.baseURL ?? b.baseURL },
                    set: { v in
                        var x = draftBackends[name] ?? b
                        x.baseURL = v
                        draftBackends[name] = x
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: .infinity)

                if (draftBackends[name]?.type ?? b.type) == .openaiCompatible {
                    Text("API key")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField("optional if using env", text: Binding(
                        get: { draftBackends[name]?.apiKey ?? b.apiKey ?? "" },
                        set: { v in
                            var x = draftBackends[name] ?? b
                            x.apiKey = v.isEmpty ? nil : v
                            draftBackends[name] = x
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)

                    Text("API key env var")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("OPENAI_API_KEY", text: Binding(
                        get: { draftBackends[name]?.apiKeyEnv ?? b.apiKeyEnv ?? "" },
                        set: { v in
                            var x = draftBackends[name] ?? b
                            x.apiKeyEnv = v.isEmpty ? nil : v
                            draftBackends[name] = x
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(14)
        .background(Color.primary.opacity(0.04))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.1), lineWidth: 1))
    }
}

