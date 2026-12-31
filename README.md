# Downloads Tray

[**Download the Windows 11 x64 installer**](https://github.com/antek80/DownloadsTray/releases/download/v1.0.3/DownloadsTray-Setup-1.0.3-x64.exe) · [Releases and checksums](https://github.com/antek80/DownloadsTray/releases) · [Po polsku](README.pl.md)

Open recent downloads from a small arrow next to the Windows clock. Select files, copy them with **Ctrl+C** or drag the group into a folder, a chat or an email.

![Downloads Tray with three files selected and a copy button in the header](docs/panel.png)

![Review the selected files before moving them to the Recycle Bin](docs/confirm.png)

## Install

1. Download **DownloadsTray-Setup-1.0.3-x64.exe** and run it on Windows 11 x64.
2. Choose whether to start at sign-in. Setup installs for your account. The published 1.0.3 installer includes PowerShell. Starting with the 1.0.4 source build, the app uses Windows .NET Framework and WPF.
3. Launch **Downloads Tray** from Start. The app runs in the notification area without a taskbar button. Starting with 1.0.4 it requests a place beside the clock once per new icon. Windows controls final placement. If the arrow is hidden, drag it from the overflow menu to the clock.

The 1.0.3 installer is unsigned. See the [Code signing policy](CODE_SIGNING.md) for the status of the proposed SignPath Foundation integration. Windows may display a warning or block installation. The release includes a SHA-256 checksum. Uninstall from **Settings → Apps → Installed apps → Downloads Tray**.

## Use

| Action | How |
| --- | --- |
| Choose a folder | Right-click the tray icon or panel header, or press **Shift+F10** in the panel. Select **Choose folder…**. **Restore Downloads** returns to the default. This changes only the list, leaving browser settings alone. |
| Scroll through the folder | Use the mouse wheel, scrollbar, arrow keys, Page Up/Down, Home or End. Files remain selected as you scroll. |
| Sort the list | Right-click the tray icon or panel header, then choose **Sort by**. Sort by date, name, size or file extension in either direction. Active downloads stay at the top. |
| Preview a file | Hover over a thumbnail for a larger view. Click the eye or select one file and press **Space**. Press **Esc** to close. |
| Recycle selected files | Click the trash icon or press **Delete** and confirm the list. Only completed files on local fixed drives are eligible. Links and cloud placeholders are excluded. |
| Open a file | Click its name with nothing selected. Executables and some other types are shown in Explorer. |
| Show in Explorer | Click the folder icon on the right. |
| Pick files | Use checkboxes or Ctrl+click. Shift+click selects a range. |
| Select all visible completed files | Ctrl+A |
| Copy files | Click the copy icon or press Ctrl+C, then Ctrl+V at the destination. |
| Drag a group | Drag the name or icon of a selected file. Hold Shift before dragging to request a move. |
| Clear selection or close | Esc |

The app follows the Windows theme and uses Polish on Polish Windows, English elsewhere. The menu controls previews and startup. The panel shows up to eight files at a time in the selected order from the chosen folder (Downloads by default), including locally copied files. A yellow dot indicates a partial file such as `.crdownload` or `.part`. A green dot indicates new completed files. Detection depends on the way the downloading app writes files.

## Download progress

The source build adds **Browser download progress** to the tray icon's right-click menu. The list and the short notification show percentage, estimated time left and speed. Estimates disappear when a transfer stalls. When the total is unknown the app shows the downloaded size and speed.

This option is off by default. For active .crdownload files it checks local shared_proto_db journals in standard Vivaldi, Chrome, Edge and Brave profiles, matching the temporary path and start time. It does not open browsing history or transmit data. Availability depends on browser version and mode. The preference is saved in %LOCALAPPDATA%\DownloadsTray\browser-progress.

## Build and test

The C# application runs on Windows 11 x64 using the system .NET Framework. No separate runtime download is required. The build scripts use PowerShell 7.2 or newer and the Windows .NET Framework compiler. Run these commands from the repository root.

```powershell
pwsh -NoProfile -File .\installer\Compile.ps1 -Tests
pwsh -NoProfile -File .\tests\Smoke.ps1 -Ui en
pwsh -NoProfile -File .\tests\Smoke.ps1 -Ui pl
.\app\DownloadsTray.exe
```

Pass `-en` or `-pl` to override the UI language. Tests use temporary fixtures and exercise file transfer data and confirmation UI without changing the clipboard or recycling user files.

To build the installer, install Inno Setup 6.7.4 and run `pwsh -NoProfile -File .\installer\Build.ps1`. The build runs tests in both languages and writes the installer to `dist`. The installer packages DownloadsTray.exe, DocumentPreview.exe and the MIT license. During an upgrade it compares legacy files against `installer/legacy-1.0.3.txt`, a SHA-256 inventory of the previous release, and retires matching files. The [signing workflow](installer/SIGNING.md) requires SignPath approval and configuration.

## Privacy and licensing

File monitoring runs locally. No account or server is required. Previews read up to 32,768 characters of plain text or display common images using installed Windows codecs. The panel and notifications show thumbnails for common images, PDF page one and embedded PPTX/DOCX previews. Office files without thumbnails use a text excerpt from the first slide or document when available. Previews are generated locally in the background. Automatic previews skip files over 64 MB, UNC paths, links and offline placeholders. Unsupported files show details. The sorting preference is saved locally in %LOCALAPPDATA%\DownloadsTray\sort.txt. A custom folder path is saved in %LOCALAPPDATA%\DownloadsTray\folder.txt. The preview preference and any error log are stored alongside the executable. Review file paths before sharing logs or screenshots.

The app is [MIT licensed](LICENSE).
