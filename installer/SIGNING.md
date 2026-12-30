# Maintainer checklist for signed releases

The [code signing policy](../CODE_SIGNING.md) records the current status. This workflow needs GitHub-hosted Windows runners and SignPath Foundation approval. Signing is disabled until those prerequisites are met.

1. Review the [Foundation conditions](https://signpath.org/terms) and [GitHub connector requirements](https://docs.signpath.io/trusted-build-systems/github). Enable MFA on maintainer accounts. Configure the GitHub project in SignPath with a manually approved signing policy restricted to this repository, its main branch and release workflow.
2. Configure the default artifact as a ZIP with one PE installer named `DownloadsTray-Setup-1.0.3-x64.exe`. Restrict the product name to `Downloads Tray` and the product version to `1.0.3`. Require timestamped Authenticode signing. Review the actual publisher name on approval before using the validation script.
3. Set the GitHub Actions variables `SIGNPATH_ORGANIZATION_ID`, `SIGNPATH_PROJECT_SLUG` and `SIGNPATH_SIGNING_POLICY_SLUG` using the assigned values. Store only the scoped submitter token in the GitHub Actions secret `SIGNPATH_API_TOKEN`. Never commit credentials.
4. Trigger **Build and verify signed installer** from main. Review the exact commit, build log and signing request before manually approving it in SignPath. If the run times out, check the existing signing request before retrying.
5. Review the packaged result, verify the signature again on a clean Windows device and check the installation and uninstall experience. Publish the verified signed EXE and its matching SHA256SUMS.txt under a new release tag for the same commit. Never replace an unsigned release in place.
6. Only after enrollment, update the signing status and attribution on the homepage and release page as required by the Foundation.

For a separate signature check run `pwsh -NoProfile -File ./installer/Check-SignedSetup.ps1 -Path ./signed/DownloadsTray-Setup-1.0.3-x64.exe -Version 1.0.3`. The script rejects unsigned files and writes the checksum only after validation succeeds.
