import SwiftUI

struct CreateItemSheet: View {
    let folders: [String]
    let presetModels: [String]
    let templates: [String]
    let customTemplates: [AITemplate]
    let onCancel: () -> Void
    let onCreate: (CreateItemPayload) -> Void

    @State private var kind: CreateKind
    @State private var title = ""
    @State private var articleURL = ""
    @State private var folderSelection: String
    @State private var isCreatingNewFolder = false
    @State private var newFolderName = ""
    @State private var template = "Standard Summary"
    @State private var model: String
    @State private var autoStartRecording: Bool
    @State private var showsOptions = false
    @FocusState private var focusedField: Field?
    private enum Field { case title, links, folder }

    init(initialKind: CreateKind, folders: [String], presetModels: [String], templates: [String],
         customTemplates: [AITemplate], initialFolder: String, initialModel: String,
         onCancel: @escaping () -> Void, onCreate: @escaping (CreateItemPayload) -> Void) {
        self.folders = folders
        self.presetModels = presetModels
        self.templates = templates
        self.customTemplates = customTemplates
        self.onCancel = onCancel
        self.onCreate = onCreate
        _kind = State(initialValue: initialKind)
        _folderSelection = State(initialValue: initialFolder)
        _model = State(initialValue: initialModel)
        _autoStartRecording = State(initialValue: initialKind == .meeting)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            QuernSheetHeader(title: kind == .article ? "Import links" : "New \(kind.title.lowercased())",
                             systemImage: kind.icon, onClose: onCancel)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Picker("Create", selection: $kind) {
                        ForEach(CreateKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .onChange(of: kind) { _, kind in
                        autoStartRecording = kind == .meeting
                        focusedField = kind == .article ? .links : .title
                    }

                    if kind == .article {
                        QuernLabeledField(label: "Links") {
                            TextEditor(text: $articleURL)
                                .font(.body).frame(height: 112)
                                .gristFieldStyle().focused($focusedField, equals: .links)
                                .overlay(alignment: .topLeading) {
                                    if articleURL.isEmpty {
                                        Text("Paste article or YouTube links")
                                            .foregroundStyle(.tertiary).padding(16).allowsHitTesting(false)
                                    }
                                }
                        }
                    } else {
                        QuernLabeledField(label: "Title") {
                            TextField(kind == .meeting ? "Untitled meeting" : "Untitled note", text: $title)
                                .textFieldStyle(.plain).gristFieldStyle()
                                .focused($focusedField, equals: .title)
                        }
                    }

                    QuernLabeledField(label: "Folder") {
                        HStack {
                            if isCreatingNewFolder {
                                TextField("New folder name", text: $newFolderName)
                                    .textFieldStyle(.roundedBorder).focused($focusedField, equals: .folder)
                                Button("Cancel") { isCreatingNewFolder = false }
                            } else {
                                Picker("Folder", selection: $folderSelection) {
                                    Text("Unfiled").tag("")
                                    ForEach(folders.sorted(), id: \.self) { Text($0).tag($0) }
                                }
                                .labelsHidden()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                Button {
                                    isCreatingNewFolder = true
                                    focusedField = .folder
                                } label: { Image(systemName: "folder.badge.plus") }
                                .help("New folder").accessibilityLabel("New folder")
                            }
                        }
                    }

                    if kind == .meeting {
                        Toggle("Start recording immediately", isOn: $autoStartRecording)
                            .toggleStyle(.checkbox)
                        DisclosureGroup("Summary options", isExpanded: $showsOptions) {
                            VStack(spacing: 12) {
                                Picker("Format", selection: $template) {
                                    ForEach(templates, id: \.self) { Text($0).tag($0) }
                                    ForEach(customTemplates) { Text($0.name).tag($0.name) }
                                }
                                Picker("Model", selection: $model) {
                                    ForEach(Array(Set(presetModels + [model])).sorted(), id: \.self) { Text($0).tag($0) }
                                }
                            }.padding(.top, 12)
                        }
                    }
                }
                .padding(24)
            }
            QuernSheetFooter {
                Button("Cancel", action: onCancel)
            } trailing: {
                Button(primaryTitle, action: create)
                    .buttonStyle(.borderedProminent)
                    .disabled((kind == .article && ImportURLParser.parse(articleURL).isEmpty)
                              || (isCreatingNewFolder && newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 520, height: kind == .meeting ? 460 : 420)
        .onAppear { focusedField = kind == .article ? .links : .title }
    }

    private var primaryTitle: String {
        switch kind {
        case .meeting: autoStartRecording ? "Record meeting" : "Create meeting"
        case .note: "Create note"
        case .article:
            ImportURLParser.parse(articleURL).count > 1 ? "Import links" : "Import link"
        }
    }

    private func create() {
        let folder = (isCreatingNewFolder ? newFolderName : folderSelection).trimmingCharacters(in: .whitespacesAndNewlines)
        onCreate(CreateItemPayload(kind: kind, title: title, folderName: folder.isEmpty ? nil : folder,
                                  template: kind == .meeting ? template : "Note", model: model,
                                  autoStartRecording: kind == .meeting && autoStartRecording,
                                  articleURL: kind == .article ? articleURL.trimmingCharacters(in: .whitespacesAndNewlines) : nil))
    }
}
