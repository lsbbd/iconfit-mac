# IconFit for Mac

IconFit for Mac detects visually oversized macOS app icons and adds the transparent padding they need to sit comfortably beside modern system icons. It keeps the original artwork, works offline, and never replaces the icon resource inside an app bundle.

> Early development preview. Review the safety notes before applying icons.

## Why IconFit for Mac?

Most icon managers help you find a different icon. IconFit fixes the sizing of the icon an app already has:

1. Scan installed applications.
2. Measure the visible alpha bounds of each bundled icon.
3. Flag likely outliers (more than 90% of the canvas by default).
4. Preview the original and normalized icon side by side.
5. Apply a reversible Finder custom icon.

The default target occupancy is 83%, based on the visual bounds commonly found in current macOS app icons. Both thresholds are adjustable.

## Current status

- Native SwiftUI scanner and before/after preview
- Shared `IconFitCore` Swift package
- CLI scanning and PNG rendering
- Reversible per-run manifests
- Refuses to overwrite pre-existing custom icons
- Restores only when the current Finder icon still matches the recorded IconFit fingerprint
- Never guesses an unrelated `.icns` when an app's declared icon cannot be resolved
- Traditional `.icns` app icons supported

Planned: richer backup history, explicit administrator workflow, app-update detection, and macOS Icon Composer / asset-catalog fallbacks.

## Build

Requirements: macOS 13 or later and Swift 5.10 or later. Full Xcode is recommended for tests and release packaging.

```sh
swift build
swift run IconFitApp
```

If SwiftPM cannot nest its sandbox in a restricted environment:

```sh
swift build --disable-sandbox
```

## CLI

```sh
# Read-only scan
swift run iconfit scan

# Use a different candidate threshold
swift run iconfit scan --threshold 0.94

# Explain apps skipped because their icon source cannot be resolved safely
swift run iconfit scan --verbose

# Render one normalized PNG without applying it
swift run iconfit render AppIcon.icns normalized.png --target 0.83

# Measure any supported icon or image
swift run iconfit measure normalized.png

# Apply all detected candidates after reviewing the scan
swift run iconfit apply --yes

# Restore the latest successful run
swift run iconfit restore --latest --yes
```

Some apps in `/Applications` are owned by `root`. Those operations may need an administrator-aware workflow; do not run unfamiliar source code with `sudo` without reviewing it first.

## Safety model

IconFit uses the same Finder custom-icon mechanism as pasting an image in Finder's Get Info window. This creates Finder metadata and an `Icon\r` file next to the app bundle's `Contents` directory.

- The bundled `.icns` is not replaced.
- Restore removes IconFit's Finder custom icon.
- Existing custom icons are skipped rather than overwritten.
- A restore operation preserves any icon changed by the user, another tool, or an app update after the recorded IconFit run.
- App updates may replace the app bundle and remove the custom icon.
- Normal `codesign --verify` continues to accept Finder metadata, while `codesign --strict` may report it as filesystem detritus. Restoring removes that metadata.

## Related projects

- [fileicon](https://github.com/mklement0/fileicon) provides a mature CLI for setting and removing Finder custom icons.
- [IconChanger](https://github.com/Bengerthelorf/macIconChanger) is a full icon replacement manager with community icon sources.
- [Replacicon](https://replacicon.app/) is a commercial manager that identifies legacy icons and offers replacements.

IconFit's scope is deliberately narrower: preserve the original design and normalize its visual size locally.

## License

MIT
