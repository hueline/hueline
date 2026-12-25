import Foundation

/// Loads the built-in themes shipped inside the app.
///
/// A missing, unreadable or invalid theme file never stops Hueline: the file
/// is skipped with a message and the other themes (and the default theme,
/// which lives in code) are still available.
enum ThemeLibrary {
    /// Folder inside the app's resources that holds the built-in theme files.
    static let builtInFolder = "BuiltIn"

    /// The default theme and the built-in themes from the app bundle, sorted
    /// by category; the default theme comes first in its category.
    static func builtInThemes(bundle: Bundle = .main, log: (String) -> Void) -> [Theme] {
        let urls = bundle.urls(forResourcesWithExtension: "json", subdirectory: builtInFolder) ?? []
        if urls.isEmpty { log("No built-in theme files found in the app bundle") }
        return sorted([Theme.default] + load(urls, excludingIDs: [Theme.default.id], log: log))
    }

    /// Sorts by category (as listed in `Theme.Category`), the default theme
    /// first within its category, then by name.
    static func sorted(_ themes: [Theme]) -> [Theme] {
        let categoryOrder = Theme.Category.allCases
        return themes.sorted {
            let first = categoryOrder.firstIndex(of: $0.category)!
            let second = categoryOrder.firstIndex(of: $1.category)!
            if first != second { return first < second }
            if ($0.id == Theme.default.id) != ($1.id == Theme.default.id) { return $0.id == Theme.default.id }
            return $0.name < $1.name
        }
    }

    /// Reads theme files, skipping broken files and duplicate IDs. The result
    /// is sorted with `sorted(_:)`.
    static func load(_ urls: [URL], excludingIDs: Set<String> = [], log: (String) -> Void) -> [Theme] {
        var themes: [Theme] = []
        var seenIDs = excludingIDs
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            do {
                let theme = try Theme.decode(from: Data(contentsOf: url))
                guard seenIDs.insert(theme.id).inserted else {
                    log("Skipped theme file \(url.lastPathComponent): ID \"\(theme.id)\" is already used")
                    continue
                }
                themes.append(theme)
            } catch {
                log("Skipped theme file \(url.lastPathComponent): \(describe(error))")
            }
        }
        return sorted(themes)
    }

    /// A short, readable reason for a decoding error.
    private static func describe(_ error: Error) -> String {
        func path(_ codingPath: [CodingKey]) -> String {
            codingPath.isEmpty ? "file" : codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }
                .joined(separator: ".")
        }
        switch error {
        case DecodingError.keyNotFound(let key, let context):
            return "missing \"\(key.stringValue)\" in \(path(context.codingPath))"
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            return "wrong value at \(path(context.codingPath))"
        case DecodingError.dataCorrupted(let context):
            return context.codingPath.isEmpty
                ? "not valid JSON"
                : "\(context.debugDescription) (at \(path(context.codingPath)))"
        case let error as Theme.LoadError:
            return error.description
        default:
            // Without the error's own text: it contains the full file path, and
            // with it the user's name.
            let error = error as NSError
            return "cannot be read (\(error.domain) \(error.code))"
        }
    }
}
