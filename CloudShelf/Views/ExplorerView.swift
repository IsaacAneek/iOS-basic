import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

private struct TextEditSession: Identifiable {
    let id = UUID()
    let item: ShelfItem?
    let name: String
    let content: String
}

private struct PreviewItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ExplorerView: View {
    let folderId: String?
    let title: String

    @EnvironmentObject private var auth: AuthService
    @StateObject private var service = StorageService()

    @State private var searchText = ""
    @State private var isGrid = false
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var renameTarget: ShelfItem?
    @State private var renameText = ""
    @State private var showPhotoPicker = false
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var textSession: TextEditSession?
    @State private var previewItem: PreviewItem?

    private var filteredItems: [ShelfItem] {
        guard !searchText.isEmpty else { return service.items }
        return service.items.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        Group {
            if filteredItems.isEmpty {
                ContentUnavailableView(
                    searchText.isEmpty ? "Empty Folder" : "No Results",
                    systemImage: searchText.isEmpty ? "folder" : "magnifyingglass",
                    description: Text(searchText.isEmpty ? "Tap + to add folders or files." : "Try a different search.")
                )
            } else if isGrid {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 14)], spacing: 14) {
                        ForEach(filteredItems) { item in
                            itemRow(item)
                        }
                    }
                    .padding()
                }
            } else {
                List(filteredItems) { item in
                    itemRow(item)
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(title)
        .searchable(text: $searchText, prompt: "Search files and folders")
        .safeAreaInset(edge: .bottom) {
            if let progress = service.transferProgress {
                VStack(spacing: 4) {
                    ProgressView(value: progress)
                    Text("Transferring \(Int(progress * 100))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(.ultraThinMaterial)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { isGrid.toggle() }
                } label: {
                    Image(systemName: isGrid ? "list.bullet" : "square.grid.2x2")
                }

                Menu {
                    Button("New Folder", systemImage: "folder.badge.plus") {
                        newFolderName = ""
                        showNewFolder = true
                    }
                    Button("New Text File", systemImage: "doc.badge.plus") {
                        textSession = TextEditSession(item: nil, name: "", content: "")
                    }
                    Button("Upload Photo", systemImage: "photo.badge.plus") {
                        showPhotoPicker = true
                    }
                } label: {
                    Image(systemName: "plus")
                }

                if folderId == nil {
                    Button("Sign Out", systemImage: "rectangle.portrait.and.arrow.right") {
                        auth.signOut()
                    }
                }
            }
        }
        .alert("New Folder", isPresented: $showNewFolder) {
            TextField("Folder name", text: $newFolderName)
            Button("Create") {
                let name = newFolderName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                haptic()
                Task { await service.createFolder(name: name, parentId: folderId) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename", isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField("New name", text: $renameText)
            Button("Save") {
                let name = renameText.trimmingCharacters(in: .whitespaces)
                guard let target = renameTarget, !name.isEmpty else { return }
                haptic()
                Task { await service.rename(target, to: name) }
                renameTarget = nil
            }
            Button("Cancel", role: .cancel) { renameTarget = nil }
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $selectedPhoto,
            matching: .images
        )
        .onChange(of: selectedPhoto) { _, newItem in
            guard let newItem else { return }
            Task {
                await importPhoto(from: newItem)
                selectedPhoto = nil
            }
        }
        .sheet(item: $textSession) { session in
            TextEditorView(
                fileName: session.name,
                content: session.content,
                isNew: session.item == nil
            ) { name, text in
                haptic()
                await service.saveText(text, existing: session.item, fileName: name, parentId: folderId)
            }
        }
        .sheet(item: $previewItem) { item in
            QuickLookPreview(url: item.url)
                .ignoresSafeArea()
        }
        .alert("Error", isPresented: Binding(
            get: { service.errorMessage != nil },
            set: { if !$0 { service.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(service.errorMessage ?? "")
        }
        .onAppear { service.listen(folderId: folderId) }
        .onDisappear { service.stop() }
    }

    @ViewBuilder
    private func itemRow(_ item: ShelfItem) -> some View {
        Group {
            if item.kind == .folder {
                NavigationLink {
                    ExplorerView(folderId: item.id, title: item.name)
                } label: {
                    ItemCellView(item: item, isGrid: isGrid)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    Task { await openItem(item) }
                } label: {
                    ItemCellView(item: item, isGrid: isGrid)
                }
                .buttonStyle(.plain)
            }
        }
        .contextMenu {
            if item.kind != .folder {
                Button("Download & Open", systemImage: "arrow.down.circle") {
                    Task { await openItem(item) }
                }
            }
            if item.kind == .text {
                Button("Edit", systemImage: "pencil") {
                    Task { await editTextItem(item) }
                }
            }
            Button("Rename", systemImage: "character.cursor.ibeam") {
                renameText = item.name
                renameTarget = item
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                haptic()
                Task { await service.delete(item) }
            }
        }
    }

    private func importPhoto(from item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            service.errorMessage = "Could not load the selected photo."
            return
        }
        let ext = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let fileName = "IMG_\(formatter.string(from: Date())).\(ext)"
        haptic()
        await service.upload(data: data, fileName: fileName, kind: .image, parentId: folderId)
    }

    private func openItem(_ item: ShelfItem) async {
        guard let localURL = await service.download(item) else { return }
        haptic()
        previewItem = PreviewItem(url: localURL)
    }

    private func editTextItem(_ item: ShelfItem) async {
        guard let localURL = await service.download(item),
              let content = try? String(contentsOf: localURL, encoding: .utf8) else { return }
        textSession = TextEditSession(item: item, name: item.name, content: content)
    }

    private func haptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
