# Andl4l Mac Suite

A collection of tiny, zero-telemetry native macOS utilities built in pure Swift (plus **MacVPN Share**). Every tool ships with universal Apple Silicon (`arm64`) and Intel (`x86_64`) support via [Andl4l/homebrew-tap](https://github.com/Andl4l/homebrew-tap).

🌐 **Hub:** [https://andl4l.github.io/mac-suite/](https://andl4l.github.io/mac-suite/)

| App | What it does | Install | Page |
| :--- | :--- | :--- | :--- |
| **QuotaBar** | AI quotas & API spend in your menu bar / Windows tray | `brew install --cask Andl4l/tap/quotabar` | [andl4l.github.io/quotabar](https://andl4l.github.io/quotabar/) |
| **DropShelf** | Floating drag-and-drop staging shelf on the screen edge | `brew install --cask Andl4l/tap/dropshelf` | [andl4l.github.io/mac-suite/dropshelf](https://andl4l.github.io/mac-suite/dropshelf/) |
| **SnapOCR** | Instant offline Russian + English screenshot OCR hotkey | `brew install --cask Andl4l/tap/snapocr` | [andl4l.github.io/mac-suite/snapocr](https://andl4l.github.io/mac-suite/snapocr/) |
| **MacVPN Share** | Turn a Mac into a private VLESS/REALITY or WS relay with QR | `brew install --cask Andl4l/tap/macvpn-share` | [andl4l.github.io/mac-suite/macvpn](https://andl4l.github.io/mac-suite/macvpn/) |

## Build from Source

```bash
# DropShelf (arm64 + x86_64 DMGs)
./dropshelf/build.sh

# SnapOCR (arm64 + x86_64 DMGs)
./snapocr/build.sh
```

Neither build script installs apps into `/Applications` automatically — drag the generated `.app` from the `.dmg` when you're ready to use it.

## License

MIT © [Andl4l](https://github.com/Andl4l)
