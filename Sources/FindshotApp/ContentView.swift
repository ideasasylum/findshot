import FindshotCore
import QuickLook
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } content: {
            Group {
                if model.stats.indexed == 0 && !model.isIndexing && model.query.isEmpty {
                    FirstRunView()
                } else {
                    GridView()
                }
            }
            .navigationSplitViewColumnWidth(min: 380, ideal: 620)
        } detail: {
            DetailView()
                .navigationSplitViewColumnWidth(min: 300, ideal: 360, max: 480)
        }
        .searchable(text: $model.query, placement: .toolbar, prompt: "Search text, apps, descriptions…")
        .searchSuggestions {
            ForEach(model.suggestions()) { facet in
                HStack {
                    Text("app:\(facet.value)")
                    Spacer()
                    Text(facet.count.formatted()).foregroundStyle(.secondary)
                }
                .searchCompletion(model.completion(for: facet.value))
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                IndexToolbarItem()
            }
        }
        .quickLookPreview($model.quickLookURL)
        .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

struct IndexToolbarItem: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.isIndexing {
            HStack(spacing: 8) {
                Text(label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                ProgressView(value: fraction)
                    .frame(width: 90)
                Button {
                    model.stopIndexing()
                } label: {
                    Image(systemName: "stop.fill")
                }
                .help("Stop indexing. Run it again to pick up where it stopped.")
            }
            .padding(.horizontal, 6)
        } else {
            Button {
                model.startIndexing(limit: 50)
            } label: {
                Label("Index 50 more", systemImage: "arrow.triangle.2.circlepath")
                    .labelStyle(.titleAndIcon)
            }
            .help("Download, read and describe the 50 newest screenshots that aren't indexed yet")
        }
    }

    private var fraction: Double {
        guard let p = model.progress, p.total > 0 else { return 0 }
        return Double(p.done) / Double(p.total)
    }

    private var label: String {
        guard let p = model.progress else { return "Starting…" }
        switch p.stage {
        case .scanning: return "Scanning…"
        case .text: return "Reading text \(p.done)/\(p.total)"
        case .describing: return "Describing \(p.done)/\(p.total)"
        case .done: return "Done"
        }
    }
}

struct FirstRunView: View {
    @Environment(AppModel.self) private var model
    @ViewState private var count = 50

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.stack")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tint)
            Text("\(model.stats.total.formatted()) screenshots found, none indexed yet")
                .font(.title3.weight(.semibold))
            Text("Findshot reads the text in each screenshot and writes a short description, all on this Mac. Online-only Dropbox files are downloaded to be read, then made online-only again.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 440)
            if let free = freeSpace {
                Text("\(free) free on this disk")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Picker("Index the newest", selection: $count) {
                    Text("50").tag(50)
                    Text("200").tag(200)
                    Text("1,000").tag(1000)
                    Text("All").tag(0)
                }
                .fixedSize()
                Button("Start indexing") {
                    model.startIndexing(limit: count == 0 ? nil : count)
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 4)
            Text(Paths.defaultFolder.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var freeSpace: String? {
        let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let bytes = values?.volumeAvailableCapacityForImportantUsage else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
