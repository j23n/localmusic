# What Slipcase puts into SyncKit

The library is [SyncKit](https://github.com/j23n/synckit)'s: Automerge documents and encrypted files. `MusicVault.swift` is the only file that reads and edits them. The app's ID there, `com.j23n.localmusic.app`, never changes.

## Entities

| Entity | Fields |
| --- | --- |
| `track:<SHA-256 of the file>` | `title`, `artist`, `album`, `duration`, `type` (the file's extension), `addedAt`, `lyrics`, `synced-lyrics` (JSON), and the files `blob.audio` and `blob.artwork` |
| `playlist:<UUID>` | `name`, `source` (the path of the file it was imported from), `songs`: a map from an entry's ID to its `track` and `position` |

- A song is named by its file's content, so the same file is one song on every device.
- A song without `blob.audio` isn't imported yet and doesn't count.
- Songs of one album share the file of their artwork.

## Places

The library syncs through iCloud, a folder that the person picks, or their Nextcloud (`SyncPlaces.swift`). What goes there is the same everywhere, and encrypted. In a folder and at Nextcloud it's in a folder called `LocalMusic Sync`, after the app's old name. It never changes, because every device looks for it.

## Conflicts

- **The same song imported on two devices** is one song. Both write the same tags.
- **A playlist changed on two devices** has both changes. Entries are a map by ID, and moving one changes only its position.
- **A song deleted on one device while another adds it to a playlist** is gone. The entry stays in the playlist and counts as missing.
- **A playlist deleted on one device and changed on another** comes back, and so does a song that another device imported again. A device that knew of the deletion asks whether to keep it.

## What the app asks

SyncKit's own screens ask everything about sync (its README, "The screens"). One choice there is about songs: whether all of them are kept on this device, or only downloaded when they're played. Artwork is always fetched. Turning sync off fetches every song first, whatever that choice is.
