# Conventions

Canonical location: [localapps/.claude/CONVENTIONS.md](https://github.com/j23n/localapps/blob/main/.claude/CONVENTIONS.md).

## Where LocalMusic differs

LocalMusic keeps its library in [SyncKit](https://github.com/j23n/synckit), not in a folder of files. So these parts don't hold here:

- The introduction's "no library import" and "the file system is the source of truth"
- §3: the deployment target is iOS 26, and Xcode is 26
- §5.4 and "Reload" in §13: there's no rescan. The user imports a folder, and imports it again for new songs
- §7: Settings has "Sync" and "Import" in place of the folder section
- §9: a song's ID is the SHA-256 of its file, not of its path
- §13: "Sync" is between the user's devices, and "Last Synced" is when that last happened
- §15: the build and CI follow [apple-ci](https://github.com/j23n/apple-ci), with `make`
