# Mausmark

A native macOS Quick Look extension for Markdown files. Select a `.md`
or `.markdown` file in Finder and press Space. Markdown is parsed by the
Mausmark parser (linked as a prebuilt static library) and rendered with
AppKit text views (TextKit 2). No HTML or web renderer is used.

The project is in progress. No prebuilt or notarized builds are
published; build it from source. See [Known
limitations](#known-limitations).

## Features

-   CommonMark: headings, emphasis, lists, block quotes, code blocks and
    spans, links, reference definitions, thematic breaks, hard and soft
    line breaks.
-   Pipe tables with column alignment.
-   **Document** / **Plain Text** switch at the top of the preview.
-   Live refresh when the file is saved, including atomic saves.
-   Links open only for `http`, `https` and `mailto`; link titles appear
    as tooltips.
-   Images appear as `[Image: alt text]` and are not fetched.
-   Raw HTML appears as literal monospaced text.

## Requirements

-   macOS 14 or later.
-   Xcode. The project is tested with Xcode 27.2.

## Build and test

Open `MausmarkPreview.xcodeproj` in Xcode and select the shared
**Mausmark** scheme.

For an unsigned build and tests from the command line:

    xcodebuild -project MausmarkPreview.xcodeproj -scheme Mausmark -configuration Debug CODE_SIGNING_ALLOWED=NO build test

The tests include file-watching cases that rely on real timing and take
about 10 seconds.

## Install

### From a release ZIP

Unzip `Mausmark-<version>-macOS.zip`, drag `Mausmark.app` into
`~/Applications` or `/Applications`, and open it once. The app quits
automatically without a window; Finder loads the embedded extension when
needed. These builds are ad-hoc signed, without Apple notarization. If
macOS says it cannot verify the developer, and you trust the download,
follow [Apple’s Open Anyway
instructions](https://support.apple.com/en-us/102445). In System
Settings, search for **Extensions** and enable Mausmark under **Quick
Look** if needed. Select a Markdown file in Finder and press Space; the
Mausmark preview has a **Document / Plain Text** switch.

Maintainers: run `sh scripts/package-release.sh` to build the universal
ZIP in `build/distribution/` and print its SHA-256 checksum. Before
publishing, test the downloaded ZIP on clean installations of macOS 14
and current macOS.

### From Xcode with a development team

Quick Look loads the extension only from a signed app. The project uses
automatic signing without a committed team.

1.  In Xcode, select your development team for the **Mausmark** and
    **MausmarkPreviewExtension** targets. If the bundle identifiers
    (`eu.myshkin.mausmark.preview`,
    `eu.myshkin.mausmark.preview.extension`) are not available to your
    team, change them; the extension’s identifier must start with the
    app’s.
2.  Build a Release copy:
    `xcodebuild -project MausmarkPreview.xcodeproj -scheme Mausmark -configuration Release -derivedDataPath build -allowProvisioningUpdates DEVELOPMENT_TEAM=YOUR_TEAM_ID build`
    The app is at `build/Build/Products/Release/Mausmark.app`.
3.  Copy the app to `~/Applications` or `/Applications` and open it
    once.
4.  Enable the extension in System Settings → General → Login Items &
    Extensions → Quick Look.
5.  Select a Markdown file in Finder and press Space, or run
    `qlmanage -p file.md`.

The extension registers for `net.daringfireball.markdown`, the system’s
Markdown type identifier. It does not register for plain text or change
which app opens Markdown files.

## Troubleshooting

-   Check registration: `pluginkit -m -v -p com.apple.quicklook.preview`
    should list `eu.myshkin.mausmark.preview.extension` with the path of
    the app you installed. If it points to an older copy, for example
    one in Xcode’s DerivedData, delete that copy and run `qlmanage -r`.
-   Reset Quick Look after reinstalling: `qlmanage -r`.
-   Logs: `log stream --process MausmarkPreviewExtension`, or filter by
    that process name in Console.
-   Debugging: open a preview, then in Xcode use Debug → Attach to
    Process by PID or Name… with `MausmarkPreviewExtension`.

## Uninstall

Move the installed `Mausmark.app` to the Trash.

## Using the preview

Choose **Plain Text** to see the source and **Document** to switch back.
Saving the file keeps the selected mode; opening another preview starts
in **Document** mode.

While a preview is open, the extension watches the saved file and
refreshes about 150 ms after changes stop. Unsaved editor changes are
not shown. After an atomic save (write to a temporary file, then
rename), it reopens the original path. If the file goes missing or
cannot be read for a moment, the previous preview stays and the read is
retried a few times; if the file reappears later, the watcher attaches
to it again.

From MacVim, open the current file in Quick Look with this command (the
`:S` modifier shell-escapes the absolute path):

    :!qlmanage -p %:p:S >/dev/null 2>&1 &

Leave the preview open and save the file to refresh it. No `backupcopy`
change is required.

## Parser library

The source of the Mausmark parser is not published. The prebuilt library
and its headers are distributed under the MIT License
(`Vendor/MausmarkBridge.xcframework/LICENSE`). The library includes
WHATWG HTML entity data (CC BY 4.0, `HTML-LICENSE.txt`) and Unicode data
(Unicode License v3, `UNICODE-LICENSE.txt`).

`Vendor/MausmarkBridge.xcframework` holds a universal (arm64, x86\_64)
static library, the C interface in `Headers/mausmark_bridge.h` and
`Headers/abi.h`, and `REVISION`, the parser commit it was built from.
Node kinds, list flags, text joins and table alignments are named in the
header (`MB_*`); the renderer uses those names, not numbers.
`testLibraryMatchesHeaderABI` checks that the library and the header
come from the same parser ABI.

Maintainers with access to the parser repository update the library with
`./build.sh macos-bridge -- PATH/TO/mausmark-preview/Vendor`, then run
the tests.

## Contributing

Issues and pull requests for the app and extension are welcome. Because
the parser source is not public, report parsing bugs as an issue with a
minimal Markdown sample and the expected result; parser fixes arrive as
library updates.

## Known limitations

-   Not yet verified inside the Quick Look sandbox: reopening the file
    after an atomic save without access to its parent directory, and
    opening links with the system opener.
-   The file watcher keeps a file descriptor open while a preview is
    visible. Apple’s Quick Look guidance recommends avoiding long-lived
    descriptors; behavior in the host is not yet checked.
-   Not yet checked manually in the Quick Look host: appearance
    (light/dark), selection and copy, scrolling, rapid switching between
    files, long documents, memory use.
-   Input must be UTF-8 (a BOM is accepted). The only size limit is the
    parser’s 2 GiB input bound.
-   Parsing always runs to completion; only rendering stops early when a
    newer change or another file supersedes it.
-   No syntax highlighting; images are not loaded.
-   The direct-download build has no Developer ID signature or
    notarization. Managed Macs may disallow the first-launch exception.

## License

MIT, see `LICENSE`. The parser library has its own license files, listed
under [Parser library](#parser-library).
