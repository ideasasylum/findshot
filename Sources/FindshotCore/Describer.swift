import CoreGraphics
import Foundation
import FoundationModels

public struct Description: Sendable, Equatable {
    public var app: String?
    public var windowTitle: String?
    public var summary: String
    public var kind: String
    public var tags: [String]
}

/// Describes a screenshot with Apple's on-device model. The output shape is built as a
/// dynamic schema because the `@Generable` macro plugin only ships with Xcode.
public struct Describer: Sendable {
    public static let kinds = [
        "web page", "chat", "email", "code", "terminal", "document", "spreadsheet", "design",
        "chart", "dashboard", "error", "video call", "calendar", "settings", "photo", "map", "other",
    ]

    static let instructions = """
        You write short, factual descriptions of screenshots for a personal search index.
        Name the app, website, product, document or feature that is visible. Prefer exact names \
        and spellings from the recognised text. Describe what is shown and what the person was \
        probably doing. Don't invent details that aren't visible.
        """

    let schema: GenerationSchema

    public init() throws {
        let string = DynamicGenerationSchema(type: String.self)
        let root = DynamicGenerationSchema(name: "ScreenshotDescription", properties: [
            .init(name: "app", description: "The application shown, such as Safari, Slack, iTerm or Figma. 'Unknown' if unclear.", schema: string),
            .init(name: "windowTitle", description: "The window, tab or page title if one is visible, else an empty string.", schema: string),
            .init(name: "summary", description: "Two or three sentences: what is shown and what the person was likely doing.", schema: string),
            .init(name: "kind", description: "What kind of screen this is.", schema: DynamicGenerationSchema(name: "Kind", anyOf: Self.kinds)),
            .init(name: "tags", description: "Five to eight lowercase search keywords: names, topics, products.",
                  schema: DynamicGenerationSchema(arrayOf: string, minimumElements: 3, maximumElements: 8)),
        ])
        schema = try GenerationSchema(root: root, dependencies: [])
    }

    /// The model often names the screenshot tool from the file name as the app.
    static func usableApp(_ app: String) -> String? {
        let ignored: Set = ["", "unknown", "cleanshot", "cleanshot x", "screenshot", "screencapture"]
        return ignored.contains(app.lowercased()) ? nil : app
    }

    public static func availability() -> String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(let reason): String(describing: reason)
        }
    }

    public func describe(_ image: CGImage, shot: Screenshot, ocrLimit: Int = 1500) async throws -> Description {
        do {
            return try await run(image, shot: shot, ocrLimit: ocrLimit)
        } catch let error as LanguageModelError {
            if case .contextSizeExceeded = error, ocrLimit > 300 {
                return try await run(image, shot: shot, ocrLimit: 300)
            }
            throw error
        }
    }

    private func run(_ image: CGImage, shot: Screenshot, ocrLimit: Int) async throws -> Description {
        let session = LanguageModelSession(instructions: Self.instructions)
        let text = String((shot.ocrText ?? "").prefix(ocrLimit))
        var context = "File name (CleanShot is the screenshot tool, not the app shown): \(shot.filename)"
        if shot.titleSource == "filename" {
            if let app = shot.appName { context += "\nApp (from the file name): \(app)" }
            if let title = shot.windowTitle { context += "\nWindow title (from the file name): \(title)" }
        }
        let prompt = """
            \(context)
            Text recognised in the image (may be partial or out of order):
            <<<
            \(text.isEmpty ? "(none)" : text)
            >>>
            Describe this screenshot.
            """
        let response = try await session.respond(schema: schema, options: GenerationOptions(temperature: 0.2)) {
            prompt
            Attachment(image)
        }
        let content = response.content
        let app = try content.value(String.self, forProperty: "app").trimmingCharacters(in: .whitespaces)
        let title = try content.value(String.self, forProperty: "windowTitle").trimmingCharacters(in: .whitespaces)
        return Description(
            app: Self.usableApp(app),
            windowTitle: title.isEmpty ? nil : title,
            summary: try content.value(String.self, forProperty: "summary"),
            kind: try content.value(String.self, forProperty: "kind"),
            tags: try content.value([String].self, forProperty: "tags").map { $0.lowercased() }
        )
    }
}
