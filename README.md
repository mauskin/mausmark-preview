# Mausmark

Select a `.md` or `.markdown` file in Finder and press Space. Mausmark
renders Markdown in Quick Look using AppKit and TextKit 2.

Requires macOS 14 or later. No Apple Developer account needed.

## Install

**From source** (requires Xcode, tested with 27.2):

```sh
git clone https://github.com/mauskin/mausmark-preview.git
cd mausmark-preview
./build.sh install
```

This installs `Mausmark.app` in `~/Applications` and opens it once. The app
quits without a window. Run `./build.sh install` again to update an existing
copy in `~/Applications` or `/Applications` and reset Quick Look. If both
copies exist, the script stops. Remove one copy and retry.

**From a [GitHub release](https://github.com/mauskin/mausmark-preview/releases)**
(no Xcode): download the macOS ZIP, unzip it, move `Mausmark.app` into
`~/Applications` and open it once. To update, drag the app into the folder
containing the old copy, choose **Replace**, then open it again.
If no ZIP is listed, use the source install.
Downloads are ad-hoc signed, without Apple notarization. If macOS blocks
the app and you trust the download, follow
[Apple’s Open Anyway instructions](https://support.apple.com/en-us/102445).

If Finder still shows plain text, search for **Extensions** in System
Settings and enable Mausmark under **Quick Look**. The preview has a
**Document / Plain Text** switch. Your default Markdown editor stays the same.

To uninstall, move `Mausmark.app` to the Trash.

## Usage

- Switch between **Document** and **Plain Text** to see the rendered
  document or the UTF-8 source. Each new preview starts in Document mode.
- Save in your editor to refresh the preview without changing modes.
  Mausmark checks file identity, size and modification time every 300 ms.
  It keeps the last preview while a file is missing and picks up atomic saves.
- From MacVim: `:!qlmanage -p %:p:S >/dev/null 2>&1 &`

Mausmark supports CommonMark and pipe tables with column alignment.
Links open only for `http`, `https` and `mailto`. Images appear as
`[Image: alt text]` and are never fetched. Raw HTML appears as literal text.

## Troubleshooting

Run `pluginkit -m -v -i eu.myshkin.mausmark.preview.extension` to check
which copy is registered. Remove obsolete copies, reopen the installed app
and run `qlmanage -r` to reset Quick Look.

To inspect logs, run `log stream --process MausmarkPreviewExtension`.
To debug, open a preview and attach Xcode to `MausmarkPreviewExtension`.

## Development

```sh
./build.sh          # same as ./build.sh test
./build.sh release  # universal ZIP in build/distribution/ and SHA-256 checksum
```

Pushing a `v*` tag runs the tests and publishes the ZIP on GitHub Releases.
Check a browser-downloaded ZIP on macOS 14 and current macOS before
recommending it. Quick Look sandbox behavior for atomic saves and opening
links still needs verification in Finder.

Input must be UTF-8 (optional BOM). The parser limit is just under 2 GiB.
Rendering can stop when a preview is superseded; parsing runs to completion.

## Parser and licenses

The app and extension are [MIT licensed](LICENSE). The parser source is
private. Report parser issues with a minimal Markdown example and expected
output.

`Vendor/MausmarkBridge.xcframework` contains the universal static library,
C headers, parser revision and licenses (MIT, WHATWG HTML entity data
under CC BY 4.0, Unicode License v3). `testLibraryMatchesHeaderABI` checks
the parser ABI against the headers.

To update the library from the parser repository, run
`./build.sh macos-bridge -- PATH/TO/mausmark-preview/Vendor`, then run
`./build.sh test` here.
