import Combine
import Foundation
import FirebaseAuth
import FirebaseFirestore
#if canImport(UIKit)
import UIKit
#endif

@MainActor
final class StorageService: ObservableObject {
    @Published var items: [ShelfItem] = []
    @Published var transferProgress: Double?
    @Published var errorMessage: String?

    private let db = Firestore.firestore()
    private var listener: ListenerRegistration?
    private let maxRawBytes = 680_000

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
            Task { @MainActor in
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
            contentBase64: nil,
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

        let payloadData: Data
        if kind == .image {
            guard let prepared = prepareImageData(data, maxBytes: maxRawBytes) else {
                errorMessage = "Image could not be compressed small enough for Firestore (max ~680 KB)."
                return
            }
            payloadData = prepared
        } else {
            guard data.count <= maxRawBytes else {
                errorMessage = "File is too large for Firestore (max ~680 KB)."
                return
            }
            payloadData = data
        }

        let docRef = db.collection("items").document()
        transferProgress = 0.5
        do {
            let item = ShelfItem(
                id: docRef.documentID,
                name: fileName,
                kind: kind,
                parentId: parentId,
                ownerId: uid,
                contentBase64: payloadData.base64EncodedString(),
                updatedAt: Date()
            )
            try docRef.setData(from: item)
        } catch {
            errorMessage = error.localizedDescription
        }
        transferProgress = nil
    }

    func saveText(_ text: String, existing: ShelfItem?, fileName: String, parentId: String?) async {
        guard let data = text.data(using: .utf8) else { return }
        guard data.count <= maxRawBytes else {
            errorMessage = "Text file is too large for Firestore (max ~680 KB)."
            return
        }

        if let existing, let id = existing.id {
            transferProgress = 0.5
            do {
                try await db.collection("items").document(id).updateData([
                    "contentBase64": data.base64EncodedString(),
                    "updatedAt": Date()
                ])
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
        transferProgress = 0.5
        defer { transferProgress = nil }

        var base64 = item.contentBase64
        if base64 == nil, let id = item.id {
            do {
                let doc = try await db.collection("items").document(id).getDocument()
                base64 = try doc.data(as: ShelfItem.self).contentBase64
            } catch {
                errorMessage = error.localizedDescription
                return nil
            }
        }

        guard let base64, let data = Data(base64Encoded: base64) else {
            errorMessage = "Failed to decode file data."
            return nil
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(item.id ?? UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let localURL = dir.appendingPathComponent(item.name)
            try data.write(to: localURL, options: .atomic)
            return localURL
        } catch {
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
            try await db.collection("items").document(id).delete()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func prepareImageData(_ data: Data, maxBytes: Int) -> Data? {
        if data.count <= maxBytes { return data }
        #if canImport(UIKit)
        guard var image = UIImage(data: data) else { return nil }

        for quality in stride(from: 0.8, through: 0.2, by: -0.15) {
            if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= maxBytes {
                return jpeg
            }
        }

        var maxDimension: CGFloat = 1280
        while maxDimension >= 320 {
            let size = image.size
            let scale = min(maxDimension / max(size.width, size.height), 1)
            let targetSize = CGSize(width: size.width * scale, height: size.height * scale)
            let renderer = UIGraphicsImageRenderer(size: targetSize)
            image = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: targetSize))
            }
            if let jpeg = image.jpegData(compressionQuality: 0.6), jpeg.count <= maxBytes {
                return jpeg
            }
            maxDimension -= 320
        }
        return nil
        #else
        return nil
        #endif
    }
}
