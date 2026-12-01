import SwiftUI
import AppKit

struct TemplatesSettingsView: View {
    @State private var templates: [AITemplate] = []
    @State private var selectedTemplateId: String?
    @State private var editingName = ""
    @State private var editingPrompt = ""

    private let listWidth: CGFloat = 200

    var body: some View {
        HStack(spacing: 0) {
            // Sidebar list
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text("Templates")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Button(action: createNewTemplate) {
                        Image(systemName: "plus.circle.fill")
                            .foregroundStyle(Color.accentColor)
                            .font(.body)
                    }
                    .buttonStyle(.plain)
                    .help("New template")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                ScrollView {
                    LazyVStack(spacing: 4) {
                        if templates.isEmpty {
                            Text("No templates yet")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.top, 8)
                        }
                        ForEach(templates) { template in
                            Button {
                                selectedTemplateId = template.id
                            } label: {
                                Text(template.name)
                                    .font(.system(size: 13, weight: selectedTemplateId == template.id ? .semibold : .regular, design: .rounded))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(selectedTemplateId == template.id ? Color.accentColor.opacity(0.15) : Color.clear)
                                    .foregroundStyle(selectedTemplateId == template.id ? Color.accentColor : Color.primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 12)
                }
            }
            .frame(width: listWidth)
            .frame(maxHeight: .infinity)
            .background(Color.primary.opacity(0.04))

            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(width: 1)

            // Detail / editor
            VStack(alignment: .leading, spacing: 14) {
                if selectedTemplateId != nil {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Template Name")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        TextField("Template Name", text: $editingName)
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .textFieldStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("System Prompt")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)

                        TextEditor(text: $editingPrompt)
                            .font(.system(size: 13, weight: .regular, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(10)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.primary.opacity(0.06))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
                            )
                    }
                    .frame(maxHeight: .infinity)

                    HStack {
                        Button(role: .destructive, action: deleteSelected) {
                            Text("Delete")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button("Save Changes") {
                            saveChanges()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(editingName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else {
                    Spacer()
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 28))
                            .foregroundStyle(.tertiary)
                        Text("Select a template or create a new one.")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                        Button("New template", action: createNewTemplate)
                            .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            loadTemplates()
        }
        .onChange(of: selectedTemplateId) { _, newId in
            if let id = newId, let template = templates.first(where: { $0.id == id }) {
                editingName = template.name
                editingPrompt = template.prompt
            }
        }
    }

    private func loadTemplates() {
        templates = Database.shared.fetchTemplates()
    }

    private func createNewTemplate() {
        let newId = UUID().uuidString
        let newTemplate = AITemplate(id: newId, name: "New Template", prompt: "Summarize this meeting...")
        Database.shared.saveTemplate(newTemplate)
        loadTemplates()
        selectedTemplateId = newId
    }

    private func deleteSelected() {
        guard let id = selectedTemplateId else { return }
        Database.shared.deleteTemplate(id: id)
        selectedTemplateId = nil
        loadTemplates()
    }

    private func saveChanges() {
        guard let id = selectedTemplateId else { return }
        let updated = AITemplate(id: id, name: editingName, prompt: editingPrompt)
        Database.shared.saveTemplate(updated)
        loadTemplates()
    }
}

// MARK: - Voice / TTS settings (macOS system speech only)

