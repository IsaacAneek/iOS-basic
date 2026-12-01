import SwiftUI

struct ItemCellView: View {
    let item: ShelfItem
    let isGrid: Bool

    private var iconColor: Color {
        switch item.kind {
        case .folder: return .accentColor
        case .text: return .blue
        case .image: return .orange
        }
    }

    var body: some View {
        if isGrid {
            VStack(spacing: 10) {
                Image(systemName: item.iconName)
                    .font(.system(size: 36))
                    .foregroundStyle(iconColor)
                    .frame(height: 48)
                Text(item.name)
                    .font(.subheadline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 110)
            .padding(12)
            .background(.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        } else {
            HStack(spacing: 14) {
                Image(systemName: item.iconName)
                    .font(.title2)
                    .foregroundStyle(iconColor)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(item.updatedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if item.kind == .folder {
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 4)
        }
    }
}
