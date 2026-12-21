# ECSV Quick Look

macOS Quick Look previews and Finder thumbnails for
[ECSV](https://github.com/astropy/astropy-APEs/blob/main/APE6.rst) (Enhanced
Character-Separated Values) tables, the self-describing text format written by
`astropy.table` (`Table.write("file.ecsv")`).

Out of the box, macOS doesn't know what an `.ecsv` file is, so CSV previewers
ignore these files. This package declares the file type and adds a previewer that
understands the YAML header: units, data types, formats, descriptions, and table
metadata.

![Quick Look preview of an ECSV table](docs/preview.png)

## Features

**Preview** (select a file in Finder and press Space):

- summary line: ECSV version, rows × columns, delimiter, schema
- table metadata (`meta`, including `!!omap`) as a nested list; mixin columns
  (SkyCoord, Time, Quantity) are identified
- column table: name, dtype/subtype, unit, format, description
- the raw YAML header
- the data, with a sticky column header showing units, column `format`s applied
  (a checkbox switches to the raw values), masked values shown as —, booleans
  colored, light and dark mode
- large tables: only the first 2,000 rows are rendered, but the total row count
  is still reported

**Thumbnails**: Finder icons and gallery view show a miniature of the table.

![Finder thumbnails](docs/thumbnails.png)

## Requirements

- macOS 13 (Ventura) or later, on Apple silicon or Intel
- Apple's Command Line Tools (`xcode-select --install`). Full Xcode is **not** needed.

## Install

```bash
git clone https://github.com/jchowk/ecsv-quicklook.git
cd ecsv-quicklook
./build.sh install
```

This builds the app, copies it to `~/Applications/ECSV Quick Look.app`, and
registers the extensions with Quick Look. Then select any `.ecsv` file in Finder
and press Space.

If previews don't appear, check that both "ECSV Quick Look" extensions are
enabled in **System Settings › General › Login Items & Extensions › Quick Look**.

### Updating

```bash
git pull
./build.sh install
```

### Uninstall

```bash
./build.sh uninstall
```

## Troubleshooting

- **Check the registration:**

  ```bash
  pluginkit -m -v -i io.github.jchowk.ECSVQuickLook.Preview
  pluginkit -m -v -i io.github.jchowk.ECSVQuickLook.Thumbnail
  ```

  A `+` at the start of each line means the extension is enabled.
- **Space shows only the icon and "Open with TextEdit":** Finder may still be
  holding on to an extension that was removed or replaced (for example, after
  uninstalling and reinstalling). Relaunch Finder (Option-right-click Finder in
  the Dock › Relaunch, or `killall Finder`). A normal `./build.sh install`
  update does not cause this.
- **Old generic icons stay in Finder:** Finder caches thumbnails. Run
  `qlmanage -r cache`. If the icons still don't change, restart the thumbnail
  service with `killall -9 com.apple.quicklook.ThumbnailsAgent` (macOS relaunches
  it on demand), or log out and back in.
- **Another app's preview wins:** macOS sends each file type to a single
  previewer. If another installed app also claims `.ecsv` files, remove it or
  disable its Quick Look extension in System Settings.
- **Preview the HTML output directly:** `build/ecsv2html file.ecsv out.html`
  runs the same renderer from the command line.

## How it works

- `Sources/App`: a minimal host app. Its `Info.plist` declares the type
  `org.astropy.ecsv` for the `.ecsv` extension; without it, macOS gives these
  files an anonymous `dyn.*` type that no previewer can claim. The type
  conforms to `public.text`, deliberately **not** `public.plain-text`: Apple's
  built-in text thumbnailer claims `public.plain-text` and takes priority over
  third-party thumbnailers, so Finder would show generic text icons.
- `Sources/Extension`: a data-based `QLPreviewProvider` that returns HTML.
  Quick Look HTML previews don't run JavaScript, so collapsible sections use
  `<details>` and the raw-values switch is pure CSS.
- `Sources/Thumbnail`: a `QLThumbnailProvider` that draws with AppKit.
- `Sources/Shared`: the parsing and rendering shared by both extensions:
  - `MiniYAML.swift`: a YAML-subset parser that covers what astropy writes
    (flow and block collections, `!!omap`, tags, anchors, folded scalars)
  - `ECSVTable.swift`: memory-mapped reader and tokenizer
  - `PyFormat.swift`: Python format specs
  - `HTMLRenderer.swift`

  If a header can't be parsed, the preview still shows the data and the raw
  header, with a warning.
- `build.sh` compiles everything with `swiftc`, assembles the bundles, signs
  them ad hoc, and registers them. Set `ARCHS="arm64 x86_64"` for a universal
  build, or `SIGN_ID` to sign with a Developer ID.

## Development

```bash
python tools/make_samples.py   # regenerate samples/ (needs astropy)
./build.sh                     # build only (into build/)
build/ecsv2html samples/units_masked_meta.ecsv /tmp/out.html
```

## License

BSD 3-Clause; see [LICENSE](LICENSE).
