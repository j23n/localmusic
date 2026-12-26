import Foundation

/// Remembers a folder the person picked, as a security-scoped bookmark.
struct FolderBookmark {
    /// The folder with music that songs were last imported from.
    static var music: FolderBookmark { FolderBookmark(key: "folderBookmark") }
    /// The folder that purchases are copied from.
    static var purchases: FolderBookmark { FolderBookmark(key: "purchasesFolderBookmark") }

    // Only a Mac asks for these. Elsewhere every bookmark of a picked folder
    // is security-scoped.
    #if os(macOS)
    private static let creationOptions: URL.BookmarkCreationOptions = .withSecurityScope
    private static let resolutionOptions: URL.BookmarkResolutionOptions = .withSecurityScope
    #else
    private static let creationOptions: URL.BookmarkCreationOptions = []
    private static let resolutionOptions: URL.BookmarkResolutionOptions = []
    #endif

    let key: String
    private let defaults: UserDefaults

    init(key: String, userDefaults: UserDefaults = .standard) {
        self.key = key
        self.defaults = userDefaults
    }

    /// Call it in the picker's callback: the URL it gives can only be read
    /// until the callback returns.
    @discardableResult
    func save(_ url: URL) -> Bool {
        let isAccessing = url.startAccessingSecurityScopedResource()
        defer { if isAccessing { url.stopAccessingSecurityScopedResource() } }
        do {
            defaults.set(try url.bookmarkData(options: Self.creationOptions), forKey: key)
            return true
        } catch {
            Log.persistence.error("Failed to save folder bookmark: \(error.localizedDescription)")
            return false
        }
    }

    /// Whether a folder was picked, even if it can't be found now.
    var isSaved: Bool { defaults.data(forKey: key) != nil }

    func remove() { defaults.removeObject(forKey: key) }

    func load() -> URL? {
        guard let data = defaults.data(forKey: key) else { return nil }
        var isStale = false
        do {
            let url = try URL(resolvingBookmarkData: data, options: Self.resolutionOptions, bookmarkDataIsStale: &isStale)
            if isStale { save(url) }
            return url
        } catch {
            Log.persistence.error("Failed to resolve folder bookmark: \(error.localizedDescription)")
            return nil
        }
    }
}
