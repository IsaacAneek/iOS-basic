import SwiftUI

struct TextEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State var fileName: String
    @State var content: String
    let isNew: Bool
    let onSave: (String, String) async -> Void

    var body: some View {
        NavigationStack {
            Form {
                if isNew {
                    Section("File Name") {
                        TextField("notes.txt", text: $fileName)
                            .autocorrectionDisabled()
                    }
                }
                Section("Content") {
                    TextEditor(text: $content)
                        .frame(minHeight: 260)
                }
            }
            .navigationTitle(isNew ? "New Text File" : fileName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            await onSave(fileName, content)
                            dismiss()
                        }
                    }
                    .disabled(fileName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
