import Foundation
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

@MainActor
final class StorageService: ObservableObject {
    @Published var items: [ShelfItem] = []
    @Published var transferProgress: Double?
    @Published var errorMessage: String?

    private let db = Firestore.firestore()
    private let storage = Storage.storage()
    private var listener: ListenerRegistration?

    private var uid: String? { Auth.auth().currentUser?.uid }

    func listen(folderId: String?) {
        listener?.remove()
        guard let uid else { return }

        var query: Query = db.collection("items")
            .whereField("ownerId", isEqualTo: uid)

        if let folderId {
            query = query.whereField("parentId", isEqualTo: folderId)
        } else {
            query = query.whereField("parentId", isEqualTo: NSNull())
        }

        listener = query.addSnapshotListener { [weak self] snapshot, error in
            guard let self else { return }
            if let error {
                self.errorMessage = error.localizedDescription
                return
            }
            let docs = snapshot?.documents ?? []
            self.items = docs.compactMap { try? $0.data(as: ShelfItem.self) }
                .sorted {
                    if $0.kind == .folder && $1.kind != .folder { return true }
                    if $0.kind != .folder && $1.kind == .folder { return false }
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
        }
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    func createFolder(name: String, parentId: String?) async {
        guard let uid else { return }
        let item = ShelfItem(
            name: name,
            kind: .folder,
            parentId: parentId,
            ownerId: uid,
            storagePath: nil,
            updatedAt: Date()
        )
        do {
            try db.collection("items").addDocument(from: item)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func upload(data: Data, fileName: String, kind: ItemKind, parentId: String?) async {
        guard let uid else { return }
        let docRef = db.collection("items").document()
        let path = "users/\(uid)/\(docRef.documentID)_\(fileName)"
        let ref = storage.reference().child(path)

        transferProgress = 0
        let task = ref.putData(data)
        let observer = task.observe(.progress) { [weak self] snapshot in
            Task { @MainActor in
                self?.transferProgress = snapshot.progress?.fractionCompleted ?? 0
            }
        }

        do {
            _ = try await task
            task.removeObserver(withHandle: observer)
            let item = ShelfItem(
                id: docRef.documentID,
                name: fileName,
                kind: kind,
                parentId: parentId,
                ownerId: uid,
                storagePath: path,
                updatedAt: Date()
            )
            try docRef.setData(from: item)
        } catch {
            task.removeObserver(withHandle: observer)
            errorMessage = error.localizedDescription
        }
        transferProgress = nil
    }

    func saveText(_ text: String, existing: ShelfItem?, fileName: String, parentId: String?) async {
        guard let data = text.data(using: .utf8) else { return }
        if let existing, let path = existing.storagePath, let id = existing.id {
            transferProgress = 0
            do {
                _ = try await storage.reference().child(path).putDataAsync(data)
                try await db.collection("items").document(id).updateData(["updatedAt": Date()])
            } catch {
                errorMessage = error.localizedDescription
            }
            transferProgress = nil
        } else {
            let finalName = fileName.hasSuffix(".txt") ? fileName : "\(fileName).txt"
            await upload(data: data, fileName: finalName, kind: .text, parentId: parentId)
        }
    }

    func download(_ item: ShelfItem) async -> URL? {
        guard let path = item.storagePath else { return nil }
        let localURL = FileManager.default.temporaryDirectory.appendingPathComponent(item.name)
        let ref = storage.reference().child(path)

        transferProgress = 0
        let task = ref.write(toFile: localURL)
        let observer = task.observe(.progress) { [weak self] snapshot in
            Task { @MainActor in
                self?.transferProgress = snapshot.progress?.fractionCompleted ?? 0
            }
        }

        do {
            _ = try await task
            task.removeObserver(withHandle: observer)
            transferProgress = nil
            return localURL
        } catch {
            task.removeObserver(withHandle: observer)
            transferProgress = nil
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func rename(_ item: ShelfItem, to newName: String) async {
        guard let id = item.id else { return }
        do {
            try await db.collection("items").document(id).updateData([
                "name": newName,
                "updatedAt": Date()
            ])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ item: ShelfItem) async {
        guard let id = item.id else { return }
        do {
            if let path = item.storagePath {
                try? await storage.reference().child(path).delete()
            }
            try await db.collection("items").document(id).delete()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
