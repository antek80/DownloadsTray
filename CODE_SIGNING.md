# Code signing policy

**Status** — Downloads Tray 1.0.3 is unsigned. We are preparing to apply for free code signing through [SignPath.io](https://about.signpath.io/) with a certificate from the [SignPath Foundation](https://signpath.org/). The project has not been approved. No published release currently carries their signature.

## People and review

The project maintainer [@antek80](https://github.com/antek80) is the committer, reviewer for external contributions and designated release approver. A signing request requires manual approval before a release can be distributed as signed. New contributors should submit a pull request.

## What will be signed

The signing workflow targets the Windows x64 setup executable built from this repository. It does not submit individual Microsoft runtime files for signing. The build checks the runtime archive hash and the Microsoft signature on PowerShell before packaging.

The workflow is manually triggered on the main branch and requires an approved SignPath configuration. It checks the returned installer's Authenticode signature, timestamp, publisher, product name and version. Checksums are calculated after signing. The workflow produces an artifact for review and cannot publish a public release. The maintainer must verify the release before publication.

## Privacy

The optional browser progress feature reads recent local Chromium shared_proto_db journal entries for matching active .crdownload files. It skips URL fields, never opens the browsing history database, and keeps transfer information in memory only. It is off by default.

Downloads Tray reads the names, timestamps and sizes of files in the selected folder (Downloads by default) and uses the Windows clipboard when the user requests a copy. It automatically reads local images and PDF, DOCX and PPTX files for thumbnails, and reads text previews on request. The bundled DocumentPreview helper runs locally. The app caches up to ten previews in memory. A custom folder path is saved locally in %LOCALAPPDATA%\DownloadsTray\folder.txt. On confirmation, the app asks Windows to recycle the selected files. It does not send download history or file contents to the project, SignPath or an analytics service. The user's destination application handles files they open, paste or drag. The preview preference and any application error log stay on the device.

The bundled PowerShell runtime is a separate Microsoft component. See [Microsoft's PowerShell telemetry documentation](https://learn.microsoft.com/powershell/module/microsoft.powershell.core/about/about_telemetry) and [Microsoft's privacy statement](https://privacy.microsoft.com/privacystatement) for runtime data handling.
