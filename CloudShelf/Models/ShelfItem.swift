import Foundation
import FirebaseFirestore

enum ItemKind: String, Codable {
    case folder
    case text
    case image
}

struct ShelfItem: Identifiable, Codable, Hashable {
    @DocumentID var id: String?
    var name: String
    var kind: ItemKind
    var parentId: String?
    var ownerId: String
    var storagePath: String?
    var updatedAt: Date

    var iconName: String {
        switch kind {
        case .folder: return "folder.fill"
        case .text: return "doc.text.fill"
        case .image: return "photo.fill"
        }
    }
}
