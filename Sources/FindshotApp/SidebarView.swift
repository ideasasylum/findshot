import FindshotCore
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            Section("Library") {
                row("All screenshots", count: model.stats.indexed, systemImage: "photo.on.rectangle", active: model.query.isEmpty) {
                    model.query = ""
                }
                row("Last 7 days", systemImage: "clock", active: model.query.contains("after:")) {
                    model.showRecent()
                }
            }
            if !model.facets.years.isEmpty {
                Section("Date") {
                    ForEach(model.facets.years) { year in
                        row(year.value, count: year.count, active: model.isActive("year", year.value)) {
                            model.toggle("year", year.value)
                        }
                    }
                }
            }
            if !model.facets.apps.isEmpty {
                Section("Apps") {
                    ForEach(model.facets.apps) { app in
                        row(app.value, count: app.count, active: model.isActive("app", app.value)) {
                            model.toggle("app", app.value)
                        }
                    }
                }
            }
            if !model.facets.kinds.isEmpty {
                Section("Kinds") {
                    ForEach(model.facets.kinds) { kind in
                        row(kind.value.capitalized, count: kind.count, active: model.isActive("kind", kind.value)) {
                            model.toggle("kind", kind.value)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            Text("\(model.stats.indexed.formatted()) of \(model.stats.total.formatted()) indexed")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
        }
    }

    private func row(_ title: String, count: Int? = nil, systemImage: String? = nil, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                if let systemImage {
                    Image(systemName: systemImage).frame(width: 16)
                }
                Text(title).lineLimit(1)
                Spacer()
                if let count {
                    Text(count.formatted())
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 3)
        .padding(.horizontal, 6)
        .background(active ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
    }
}
