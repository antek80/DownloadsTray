# Downloads Tray

[**Download the Windows 11 x64 installer**](https://github.com/antek80/DownloadsTray/releases/download/v1.0.1/DownloadsTray-Setup-1.0.1-x64.exe) · [Releases and checksums](https://github.com/antek80/DownloadsTray/releases) · [Po polsku](README.pl.md)

Open recent downloads from a small arrow next to the Windows clock. Select files, copy them with **Ctrl+C** or drag the group into a folder, a chat or an email.

![Downloads Tray with three files selected and a copy button in the header](docs/panel.png)

## Install

1. Download **DownloadsTray-Setup-1.0.1-x64.exe** and run it on Windows 11 x64.
2. Choose whether to start at sign-in. Setup installs for your account and includes its own PowerShell runtime.
3. Launch **Downloads Tray** from Start. If Windows hides the arrow in the overflow menu, drag it next to the clock.

The 1.0.1 installer is unsigned. See the [Code signing policy](CODE_SIGNING.md) for the status of the proposed SignPath Foundation integration. Windows may display a warning or block installation. The release includes a SHA-256 checksum. Uninstall from **Settings → Apps → Installed apps → Downloads Tray**.

## Use

| Action | How |
| --- | --- |
| Open a file | Click its name with nothing selected. Executables and some other types are shown in Explorer. |
| Show in Explorer | Click the folder icon on the right. |
| Pick files | Use checkboxes or Ctrl+click. Shift+click selects a range. |
| Select all visible completed files | Ctrl+A |
| Copy files | Click the copy icon or press Ctrl+C, then Ctrl+V at the destination. |
| Drag a group | Drag the name or icon of a selected file. Hold Shift before dragging to request a move. |
| Clear selection or close | Esc |

The app follows the Windows theme and uses Polish on Polish Windows, English elsewhere. The menu controls previews and startup. The panel shows up to eight recent files from the system Downloads folder, including locally copied files. A yellow dot indicates a partial file such as `.crdownload` or `.part`. A green dot indicates new completed files. Detection depends on the way the downloading app writes files.

## Build and test

For source builds use Windows 11 and PowerShell 7.2 or newer. Run from the repository root.

```powershell
pwsh -NoProfile -STA -File .\app\DownloadsTray.ps1
pwsh -NoProfile -STA -File .\tests\Smoke.ps1 -Ui en
pwsh -NoProfile -STA -File .\tests\Smoke.ps1 -Ui pl
```

Pass `-Language en` or `-Language pl` to override the UI language. Tests use temporary fixtures and mock clipboard writes and the final drag operation. Add `-Render` to refresh the screenshot.

To build the installer from a clean checkout, install Inno Setup 6.3 or later in the 6.x series and run `pwsh -NoProfile -File .\installer\Build.ps1`. The build verifies the pinned Microsoft PowerShell archive and executable, runs both language tests and writes the installer to `dist`. The manual [signing workflow](installer/SIGNING.md) requires SignPath approval and configuration. It is designed to check the signed installer on a Windows runner before manual publication.

## Privacy and licensing

File monitoring runs locally. No account or server is required. The preview preference and any error log are stored alongside the script. Review file paths before sharing logs or screenshots.

The app is [MIT licensed](LICENSE). The installer bundles Microsoft PowerShell with its own license and third-party notices under `runtime`.
