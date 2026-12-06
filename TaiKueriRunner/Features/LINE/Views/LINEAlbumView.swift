import SwiftUI
import UIKit

// One album in the media gallery's album tab. The cached photo count and the
// first thumbnail are loaded from the same LINEMediaStore used by chat rows.
struct LINEAlbumListRow: View {
    let album: LINEAlbumSummary
    let chatTitle: String
    let mediaStore: LINEMediaStore?
    let showsChat: Bool
    @State private var cachedCount: Int?
    @State private var firstPhotoID: String?
    @State private var firstPreviewOID: String?

    private var statusText: String {
        guard let cachedCount else { return L("確認中…") }
        let cache: String
        if cachedCount > 0 {
            cache = L("キャッシュ \(String(describing: cachedCount.formatted()))枚")
        } else {
            cache = firstPreviewOID == nil ? L("キャッシュなし") : L("プレビュー")
        }
        if let photoCount = album.photoCount {
            return L("全 \(String(describing: photoCount.formatted()))件") + " / " + cache
        }
        return cache
    }

    var body: some View {
        HStack(spacing: 10) {
            LINEAlbumThumbnail(album: album.album, chatMID: album.chatMID,
                               mediaStore: mediaStore, photoID: firstPhotoID,
                               previewMediaOID: firstPreviewOID)
            VStack(alignment: .leading, spacing: 3) {
                Text(album.album.name).font(.subheadline).lineLimit(1)
                if showsChat {
                    Text(chatTitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(statusText).font(.caption2).foregroundStyle(.tertiary)
                Text(album.lastUpdated.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .task(id: "\(album.chatMID)-\(album.album.id)") { await load() }
    }

    private func load() async {
        guard let mediaStore else {
            cachedCount = 0
            return
        }
        let ids = await mediaStore.albumPhotoIDs(chatMID: album.chatMID, albumID: album.album.id)
        guard !Task.isCancelled else { return }
        cachedCount = ids.count
        firstPhotoID = ids.first
        firstPreviewOID = ids.isEmpty ? album.album.previewMediaOIDs.first : nil
    }
}

struct LINEAlbumThumbnail: View {
    let album: LINEMessageAlbum
    let chatMID: String
    let mediaStore: LINEMediaStore?
    let photoID: String?
    let previewMediaOID: String?
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(.secondarySystemBackground))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if failed || (photoID == nil && previewMediaOID == nil) {
                Image(systemName: "rectangle.stack")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .task(id: "\(chatMID)-\(album.id)-\(photoID ?? "")-\(previewMediaOID ?? "")") {
            await load()
        }
        .onDisappear { image = nil }
    }

    private func load() async {
        failed = false
        guard let mediaStore else {
            failed = true
            return
        }
        let data: Data?
        if let photoID {
            data = await mediaStore.albumPhoto(chatMID: chatMID, albumID: album.id, photoID: photoID)
        } else if let previewMediaOID {
            data = await mediaStore.albumPreviewPhoto(mediaOID: previewMediaOID)
        } else {
            failed = true
            return
        }
        guard let data, let loaded = UIImage(data: data) else {
            failed = true
            return
        }
        guard !Task.isCancelled else { return }
        image = loaded
    }
}

// Album notifications are shown as a compact card in the chat. The photos are
// read from LINE's Album Cache (only photos that were already displayed on this
// device); nothing is downloaded or written.
struct LINEAlbumMessageView: View {
    let album: LINEMessageAlbum
    let chatMID: String
    let mediaStore: LINEMediaStore?
    @State private var previews: [UIImage] = []
    @State private var loading = true
    @State private var showingAlbum = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "rectangle.stack")
                    .font(.subheadline)
                    .foregroundStyle(.tint)
                Text(album.name)
                    .font(.subheadline.bold())
                    .lineLimit(1)
                Spacer(minLength: 4)
                if album.addedCount > 0 {
                    Text("+\(String(describing: album.addedCount.formatted()))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if loading {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .padding(.vertical, 12)
            } else if previews.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle.angled")
                    Text("キャッシュされた写真はありません")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 4),
                                    GridItem(.flexible(), spacing: 4)], spacing: 4) {
                    ForEach(Array(previews.prefix(4).enumerated()), id: \.offset) { _, image in
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 72)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            if !loading {
                Text("タップしてキャッシュ内の写真を表示")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(8)
        .frame(maxWidth: 240, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .onTapGesture {
            if !loading { showingAlbum = true }
        }
        .task(id: "\(chatMID)-\(album.id)") { await load() }
        .sheet(isPresented: $showingAlbum) {
            LINEAlbumView(album: album, chatMID: chatMID, mediaStore: mediaStore)
        }
    }

    private func load() async {
        loading = true
        previews = []
        guard let mediaStore else {
            loading = false
            return
        }
        let ids = await mediaStore.albumPhotoIDs(chatMID: chatMID, albumID: album.id)
        var images: [UIImage] = []
        for id in ids.prefix(4) {
            if let data = await mediaStore.albumPhoto(chatMID: chatMID, albumID: album.id, photoID: id),
               let image = UIImage(data: data) {
                images.append(image)
            }
            if images.count == 4 { break }
        }
        // Some albums only have the notification thumbnails cached.
        if images.isEmpty {
            for oid in album.previewMediaOIDs.prefix(4) {
                if let data = await mediaStore.albumPreviewPhoto(mediaOID: oid),
                   let image = UIImage(data: data) {
                    images.append(image)
                }
            }
        }
        guard !Task.isCancelled else { return }
        previews = images
        loading = false
    }
}

// Full list of cached photos for one album. The grid loads each cached JPEG on
// demand and reuses the same full-screen viewer as ordinary chat images.
struct LINEAlbumView: View {
    let album: LINEMessageAlbum
    let chatMID: String
    let mediaStore: LINEMediaStore?
    @Environment(\.dismiss) private var dismiss
    @State private var photoIDs: [String] = []
    @State private var fallbackImages: [UIImage] = []
    @State private var loading = true
    @State private var selectedImage: UIImage?

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView("読み込み中…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if !photoIDs.isEmpty {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 4)], spacing: 4) {
                            ForEach(photoIDs, id: \.self) { id in
                                LINEAlbumPhotoCell(chatMID: chatMID, albumID: album.id,
                                                    photoID: id, mediaStore: mediaStore) { image in
                                    selectedImage = image
                                }
                            }
                        }
                        .padding(4)
                    }
                } else if !fallbackImages.isEmpty {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 4)], spacing: 4) {
                            ForEach(Array(fallbackImages.enumerated()), id: \.offset) { _, image in
                                Button { selectedImage = image } label: {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(minWidth: 0, maxWidth: .infinity)
                                        .aspectRatio(1, contentMode: .fit)
                                        .clipped()
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                    }
                } else {
                    ContentUnavailableView {
                        Label("キャッシュされた写真はありません", systemImage: "photo.on.rectangle.angled")
                    } description: {
                        Text("LINEで一度開いたアルバムの写真だけを表示できます。未表示の写真はサーバーにあります。")
                    }
                }
            }
            .navigationTitle(album.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .task { await load() }
            .sheet(isPresented: Binding(get: { selectedImage != nil },
                                        set: { if !$0 { selectedImage = nil } })) {
                if let selectedImage { LINEFullImageView(image: selectedImage) }
            }
        }
    }

    private func load() async {
        guard let mediaStore else {
            loading = false
            return
        }
        let ids = await mediaStore.albumPhotoIDs(chatMID: chatMID, albumID: album.id)
        if Task.isCancelled { return }
        if ids.isEmpty {
            var images: [UIImage] = []
            for oid in album.previewMediaOIDs {
                if let data = await mediaStore.albumPreviewPhoto(mediaOID: oid),
                   let image = UIImage(data: data) {
                    images.append(image)
                }
            }
            fallbackImages = images
        } else {
            photoIDs = ids
        }
        loading = false
    }
}

private struct LINEAlbumPhotoCell: View {
    let chatMID: String
    let albumID: String
    let photoID: String
    let mediaStore: LINEMediaStore?
    var onOpen: (UIImage) -> Void
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(.secondarySystemBackground))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark")
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(minWidth: 0, maxWidth: .infinity)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
        .onTapGesture {
            if let image { onOpen(image) }
        }
        .task(id: "\(chatMID)-\(albumID)-\(photoID)") { await load() }
        .onDisappear { image = nil }
    }

    private func load() async {
        guard let mediaStore else {
            failed = true
            return
        }
        if let data = await mediaStore.albumPhoto(chatMID: chatMID, albumID: albumID, photoID: photoID),
           let loaded = UIImage(data: data) {
            guard !Task.isCancelled else { return }
            image = loaded
        } else {
            failed = true
        }
    }
}
