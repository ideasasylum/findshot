import AppKit
import FindshotCore
import SwiftUI

struct GridView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            header
            Divider()
            if model.results.isEmpty {
                emptyState
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 260), spacing: 14)], spacing: 18) {
                            ForEach(model.results) { result in
                                GridCell(result: result, isSelected: result.id == model.selected?.id)
                                    .id(result.id)
                                    .onTapGesture { model.selectedID = result.id }
                                    .onTapGesture(count: 2) { model.open(result.screenshot) }
                                    .contextMenu { ShotActions(shot: result.screenshot) }
                            }
                        }
                        .padding(16)
                    }
                    .focusable()
                    .focusEffectDisabled()
                    .onKeyPress(.space) {
                        model.quickLookURL = model.selected?.url
                        return .handled
                    }
                    .onKeyPress(keys: [.leftArrow, .rightArrow]) { press in
                        move(by: press.key == .leftArrow ? -1 : 1, proxy: proxy)
                        return .handled
                    }
                }
            }
        }
    }

    private var header: some View {
        @Bindable var model = model
        return HStack {
            if let similar = model.similarTo {
                Text("Similar to")
                    .foregroundStyle(.secondary)
                Text(similar.windowTitle ?? similar.filename)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Button {
                    model.clearSimilar()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Back to search")
            } else {
                Text(resultLabel)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Sort", selection: $model.sort) {
                Text("Relevance").tag(ResultSort.relevance)
                Text("Newest first").tag(ResultSort.newest)
                Text("Oldest first").tag(ResultSort.oldest)
            }
            .fixedSize()
            .disabled(model.similarTo != nil)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var resultLabel: String {
        let n = model.results.count
        let count = n >= 1000 ? "1,000+" : n.formatted()
        return model.query.isEmpty ? "\(count) indexed screenshots" : "\(count) \(n == 1 ? "result" : "results")"
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text(model.query.isEmpty ? "Nothing indexed yet" : "No screenshots match “\(model.query)”")
                .font(.headline)
            Text("Check the spelling, or remove a filter.")
                .foregroundStyle(.secondary)
            Text("\(model.stats.indexed.formatted()) of \(model.stats.total.formatted()) screenshots are indexed so far.")
                .font(.callout)
                .foregroundStyle(.tertiary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func move(by offset: Int, proxy: ScrollViewProxy) {
        guard let current = model.results.firstIndex(where: { $0.id == model.selected?.id }) else { return }
        let next = min(max(current + offset, 0), model.results.count - 1)
        model.selectedID = model.results[next].id
        proxy.scrollTo(model.results[next].id)
    }
}

struct GridCell: View {
    let result: SearchResult
    let isSelected: Bool

    var body: some View {
        let shot = result.screenshot
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay { Thumbnail(shot: shot) }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator, lineWidth: 0.5))
                .padding(3)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(isSelected ? Color.accentColor : .clear, lineWidth: 3)
                )
            VStack(alignment: .leading, spacing: 1) {
                Text(shot.appName ?? shot.kind?.capitalized ?? "Screenshot")
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(shot.capturedAt.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 3)
        }
        .contentShape(Rectangle())
        .help(shot.summary ?? shot.windowTitle ?? shot.filename)
    }
}

struct Thumbnail: View {
    let shot: Screenshot
    @ViewState private var image: NSImage?

    var body: some View {
        Rectangle().fill(.quaternary).overlay {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else if shot.indexedAt == nil {
                VStack(spacing: 4) {
                    Image(systemName: shot.isVideo ? "film" : "photo")
                    Text("Not indexed").font(.caption2)
                }
                .foregroundStyle(.secondary)
            }
        }
        .overlay {
            if shot.isVideo, image != nil {
                Image(systemName: "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.white, .black.opacity(0.45))
            }
        }
        .clipped()
        .task(id: shot.id) {
            image = await ThumbnailCache.shared.image(for: shot)
        }
    }
}

actor ThumbnailCache {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSNumber, NSImage>()

    func image(for shot: Screenshot) -> NSImage? {
        guard let id = shot.id else { return nil }
        if let cached = cache.object(forKey: NSNumber(value: id)) { return cached }
        guard let url = shot.thumbnailURL, let image = NSImage(contentsOf: url) else { return nil }
        cache.setObject(image, forKey: NSNumber(value: id))
        return image
    }
}

struct ShotActions: View {
    @Environment(AppModel.self) private var model
    let shot: Screenshot

    var body: some View {
        Button("Quick Look") { model.quickLookURL = shot.url }
        Button("Open") { model.open(shot) }
        Button("Reveal in Finder") { model.reveal(shot) }
        Divider()
        Button("Copy Image") { model.copyImage(shot) }
        Button("Copy Text") { model.copyText(shot) }
            .disabled((shot.ocrText ?? "").isEmpty)
        Divider()
        Button("Show Similar") { model.showSimilar(shot) }
            .disabled(shot.featurePrint == nil)
    }
}
