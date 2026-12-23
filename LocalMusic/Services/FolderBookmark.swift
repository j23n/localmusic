import Foundation

/// Remembers a folder the person picked, as a security-scoped bookmark.
struct FolderBookmark {
    /// The folder with music that songs were last imported from.
    static var music: FolderBookmark { FolderBookmark(key: "folderBookmark") }
    /// The folder that SyncKit's objects go to.
    static var sync: FolderBookmark { FolderBookmark(key: "syncFolderBookmark") }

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
            defaults.set(try url.bookmarkData(), forKey: key)
            return true
        } catch {
            Log.persistence.error("Failed to save folder bookmark: \(error.localizedDescription)")
            return false
        }
    }

    func load() -> URL? {
        guard let data = defaults.data(forKey: key) else { return nil }
        var isStale = false
        do {
            let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
            if isStale { save(url) }
            return url
        } catch {
            Log.persistence.error("Failed to resolve folder bookmark: \(error.localizedDescription)")
            return nil
        }
    }
}
