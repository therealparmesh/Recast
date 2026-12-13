# Recast

Recast is a small Mac app that converts HEIC photos to JPEG or PNG, and HEVC
or ProRes videos to H.264 MP4, so they open anywhere.

## Install

Download `Recast.zip` from the
[latest release](https://github.com/therealparmesh/Recast/releases/latest),
unzip it, and drag `Recast.app` into Applications. Recast needs macOS 26 or
later and updates itself.

## Usage

Drop files on the window, or click **Choose Files…**, then click **Convert**.

| Input                                 | Output                                              |
| ------------------------------------- | --------------------------------------------------- |
| HEIC or HEIF photo                    | JPEG or PNG                                         |
| HEVC or ProRes video (`.mov`, `.mp4`) | H.264 MP4                                           |
| H.264 video                           | H.264 MP4, copied without re-encoding when possible |

A few things worth knowing:

- New files go next to the originals unless you pick a folder under
  **Save to**. Recast remembers that folder and your photo settings.
- Originals are never changed or overwritten. If `photo.jpg` already exists,
  the new file is named `photo 2.jpg`.
- Converted files leave the list. A file that fails stays in the list with the
  reason, and the next **Convert** tries it again.
- A Live Photo or burst is saved as its main still image.
- Photos are saved upright, so they display correctly even in apps that ignore
  rotation tags.

### Keyboard shortcuts

| Shortcut | Action                    |
| -------- | ------------------------- |
| ⌘O       | Add files                 |
| ⇧⌘O      | Choose a save folder      |
| Return   | Convert                   |
| Esc      | Cancel converting         |
| Delete   | Remove the selected files |
| ⇧⌘Delete | Remove all files          |

## Development

You need Xcode 26 or later and [mise](https://mise.jdx.dev).

```sh
mise run run    # build a debug copy and open it
mise run test
mise run lint   # SwiftLint
mise run app    # build a release copy in dist/
```

The app is a plain Swift package. `script/bundle.sh` wraps the build in an app
bundle, embeds Sparkle, and signs it.

## Releasing

1. Set `CFBundleShortVersionString` and `CFBundleVersion` in
   `Sources/Recast/Info.plist` to the new version.
2. Commit, then tag and push:

   ```sh
   git tag v1.1.0
   git push origin main v1.1.0
   ```

The release workflow checks that the tag matches `Info.plist`, then builds,
signs, and notarizes the app. It publishes `Recast.zip` and the Sparkle
`appcast.xml` to a GitHub release. It needs these repository secrets:

| Secret                   | Contents                                                                      |
| ------------------------ | ----------------------------------------------------------------------------- |
| `CERT_P12`               | Developer ID Application certificate, base64-encoded `.p12`                   |
| `CERT_PASSWORD`          | Password for the `.p12`                                                       |
| `SIGN_IDENTITY`          | Signing identity name, such as `Developer ID Application: Name (TEAMID)`      |
| `APPLE_ID`               | Apple ID used for notarization                                                |
| `TEAM_ID`                | Apple Developer team ID                                                       |
| `APP_PASSWORD`           | App-specific password for that Apple ID                                       |
| `SPARKLE_ED_PRIVATE_KEY` | Sparkle EdDSA private key; its public half is `SUPublicEDKey` in `Info.plist` |

## License

[MIT](LICENSE)
