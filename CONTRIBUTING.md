# Contributing to SnapFlow

Thanks for checking out SnapFlow.

## Guidelines

- Keep dependencies at **zero** (stick to Apple frameworks like `Cocoa`, `Vision`, and `CoreImage`).
- Preserve the restrained **Liquid Glass** look—prefer native `NSVisualEffectView` materials, SF Symbols, and subtle hairlines over heavy custom chrome.
- Run annotation/export regression checks with `Tests/run.sh` and test builds with `./build.sh` on macOS 13+ before opening a PR.
- Avoid committing compiled binaries or `build/` artifacts.
