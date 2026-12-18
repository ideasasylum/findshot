import AppKit
import FindshotCore
import SwiftUI

struct DetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let shot = model.selected {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Preview(shot: shot)
                        .onTapGesture { model.quickLookURL = shot.url }
                        .help("Click or press Space for Quick Look")

                    VStack(alignment: .leading, spacing: 3) {
                        Text(shot.windowTitle ?? shot.summary.map(firstSentence) ?? shot.filename)
                            .font(.headline)
                            .lineLimit(3)
                            .textSelection(.enabled)
                        Text([shot.appName, shot.capturedAt.formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                        Text(metadata(shot))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    if let summary = shot.summary {
                        section("Description") {
                            Text(summary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if shot.indexedAt != nil {
                        section("Description") {
                            Text("Not described yet.").foregroundStyle(.secondary)
                        }
                    }

                    if !shot.tagList.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(shot.tagList, id: \.self) { tag in
                                Button(tag) { model.query = tag.contains(" ") ? "\"\(tag)\"" : tag }
                                    .buttonStyle(.plain)
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }

                    if let text = shot.ocrText, !text.isEmpty {
                        section("Text in image", trailing: {
                            Button("Copy text") { model.copyText(shot) }
                                .buttonStyle(.link)
                                .font(.caption)
                        }) {
                            Text(highlighted(text, terms: model.highlightTerms))
                                .font(.system(size: 11.5, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }

                    if let error = shot.error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    HStack {
                        Button("Open") { model.open(shot) }
                        Button("Reveal in Finder") { model.reveal(shot) }
                        Button("Copy Image") { model.copyImage(shot) }
                        Button("Show Similar") { model.showSimilar(shot) }
                            .disabled(shot.featurePrint == nil)
                    }
                    .controlSize(.regular)
                }
                .padding(16)
            }
        } else {
            Text("No screenshot selected")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func section<Content: View, Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                trailing()
            }
            content()
        }
    }

    private func metadata(_ shot: Screenshot) -> String {
        var parts: [String] = []
        if let w = shot.width, let h = shot.height {
            parts.append("\(w)×\(h)" + (shot.scale > 1 ? " @\(shot.scale)x" : ""))
        }
        if let type = shot.captureType { parts.append(type) }
        parts.append(shot.ext.uppercased())
        parts.append(ByteCountFormatter.string(fromByteCount: shot.fileSize, countStyle: .file))
        return parts.joined(separator: " · ")
    }

    private func firstSentence(_ text: String) -> String {
        text.split(separator: ".", maxSplits: 1).first.map(String.init) ?? text
    }

    private func highlighted(_ text: String, terms: [String]) -> AttributedString {
        var attributed = AttributedString(text)
        guard !terms.isEmpty else { return attributed }
        let lower = text.lowercased()
        for term in terms {
            var searchStart = lower.startIndex
            while let range = lower.range(of: term, range: searchStart..<lower.endIndex) {
                if let lowerBound = AttributedString.Index(range.lowerBound, within: attributed),
                   let upperBound = AttributedString.Index(range.upperBound, within: attributed) {
                    attributed[lowerBound..<upperBound].backgroundColor = .yellow.opacity(0.55)
                    attributed[lowerBound..<upperBound].foregroundColor = .black
                }
                searchStart = range.upperBound
            }
        }
        return attributed
    }
}

struct Preview: View {
    let shot: Screenshot
    @ViewState private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(.quaternary)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .frame(maxHeight: 360)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
        .overlay(alignment: .bottomTrailing) {
            Text("Space for Quick Look")
                .font(.caption2)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
                .foregroundStyle(.white)
                .padding(8)
        }
        .task(id: shot.id) {
            image = await ThumbnailCache.shared.image(for: shot)
            guard !shot.isVideo else { return }
            let url = shot.url
            let full = await Task.detached(priority: .userInitiated) { NSImage(contentsOf: url) }.value
            if let full, !Task.isCancelled { image = full }
        }
    }

    private var aspect: CGFloat {
        guard let w = shot.width, let h = shot.height, h > 0 else { return 16 / 10 }
        return max(0.5, min(3, CGFloat(w) / CGFloat(h)))
    }
}

/// Lays out children left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, origin) in arrange(subviews, width: bounds.width).origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y), proposal: .unspecified)
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, lineHeight: CGFloat = 0, maxX: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
            maxX = max(maxX, x - spacing)
        }
        return (origins, CGSize(width: maxX, height: y + lineHeight))
    }
}
