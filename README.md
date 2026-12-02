# ShareBeacon

ShareBeacon is a macOS menu-bar application for macOS 26 (Tahoe) and newer,
including macOS 27, that keeps SMB shares available over LANs, Tailscale,
WireGuard, OpenVPN, and other routed networks. It stores credentials in the login
Keychain and is designed to restore Finder sidebar favorites after a share
reconnects.

## Features

- Multiple independently configured SMB shares
- Batch setup for a contiguous IPv4 range with numbered display names and mount folders
- Per-share automatic reconnect or on-demand mounting
- Shared Keychain credentials reused across shares
- Serialized mount operations and endpoint readiness checks
- Automatic recovery after login, network changes, sleep/wake, and disconnects
- Sleep-aware: pauses all monitoring and mount activity while the Mac sleeps
- Network-aware: pauses checks and repairs during an outage, then waits for a stable path
- Credentials kept out of URLs, configuration, process arguments, and logs
- User-owned mount points by default, without requiring administrator privileges; custom paths such as `/Volumes` are supported
- Settings window with Shares, General, and Log tabs (live log with level filter)
- Finder sidebar favorite repair with a safe no-op fallback
- Per-share Finder favorite preference with a general default and per-share override
- Named Finder aliases for mounted shares, saved to a folder you choose
- Menu-bar panel with link, free space, health and per-host traffic
- Cable move and automatic, non-destructive repair of unresponsive shares
- Liquid Glass controls via the macOS 26 and 27 design system
- macOS 26 or newer, Apple Silicon and Intel

## Installation

ShareBeacon requires macOS 26 or newer. Releases are signed with a Developer
ID certificate, notarized by Apple, and distributed through GitHub Releases.
Build this branch from source to use its batch setup and Finder alias tools.
The downloads below are for upstream ShareBeacon.

### Homebrew

Install from the ShareBeacon tap:

```bash
brew install mjoe/sharebeacon/sharebeacon
```

To update later:

```bash
brew upgrade sharebeacon
```

### Manual

Download the latest `ShareBeacon-<version>.zip` and its `.sha256` checksum from
the [releases page](https://github.com/mjoe/sharebeacon/releases), verify the
checksum, unzip, and move `ShareBeacon.app` to your Applications folder.

## Requirements

- macOS Tahoe 26 (including macOS 27) or newer
- Xcode 26 or newer, or Xcode Command Line Tools
- Access to an SMB server

New shares use a user-owned `~/Volumes/<share-name>` mount point by default, so
ShareBeacon can create it without elevated privileges. Custom mount points,
including `/Volumes/<share-name>`, can be selected when needed.

In **Settings → Shares → Add IP Range**, enter the first and last IPv4 addresses,
the common SMB share and login, and the name prefix and starting number. Preview
the generated names and mount paths before adding the shares. ShareBeacon saves
the password for each new share in the login Keychain.

## Versioning

ShareBeacon uses a two-part product version, currently `1.1`.
Release tags use the same format, for example `v1.1`. Release titles are
`ShareBeacon <version>` (for example `ShareBeacon 1.1`). Build numbers are
separate and increase for each CI build.

The two-part rule is not cosmetic: `0.10` sorts before `0.9` as plain text, so
CI compares release versions numerically and refuses a tag that is not newer
than the latest existing one.

## Build and Test

```bash
swift test
./scripts/build-release.sh
```

Use `./scripts/build-release.sh --clean` for a clean derived-data build,
`--skip-sign` when only an unsigned local artifact is needed, and `--notarize`
to submit the release to Apple notarization, then staple and validate the
ticket. Notarization accepts either `NOTARY_KEY_ID`, `NOTARY_ISSUER`, and
`NOTARY_KEY_PATH` for an App Store Connect API key, or `NOTARY_APPLE_ID`,
`NOTARY_PASSWORD`, and `NOTARY_TEAM_ID` for an Apple ID with an app-specific
password. Release ZIPs include a SHA-256 checksum.

The release build is universal. When a Developer ID Application certificate is
installed in the login keychain, `build-release.sh` signs with it (with
Hardened Runtime) instead of ad-hoc. The application does not require Full Disk
Access.

Releases are published as GitHub releases on
[mjoe/sharebeacon](https://github.com/mjoe/sharebeacon) and distributed through
the [mjoe/homebrew-sharebeacon](https://github.com/mjoe/homebrew-sharebeacon)
tap. Build and notarize the release locally, then publish it with
`gh release create` together with the ZIP and its SHA-256 checksum.

## Security

Passwords are stored as generic-password Keychain items and passed to NetFS
directly in process memory. The SMB URL contains only the host and share name.
Share configuration is stored in UserDefaults without passwords. ShareBeacon
does not use telemetry, analytics, or external APIs.

## Finder Favorites

Finder sidebar state is managed by macOS rather than a stable public API.
ShareBeacon therefore treats favorite repair as best-effort: it preserves the
user's configured mount path, attempts a non-destructive repair after mounting,
and never makes mounting depend on sidebar manipulation.

To create a favorite initially, configure and save the share, mount it, then
choose **Add to Finder Favorites** from that share's menu. ShareBeacon also
attempts this automatically after every successful reconnect. If Finder does
not refresh immediately, relaunch Finder once.

Use **Create Finder Alias** from a mounted share’s menu or **Create Finder
Aliases** from Settings to save shortcuts with the shares’ display names.
Choose Desktop to put them there. Existing files are preserved, and macOS
continues to use the server’s SMB share name for the volume itself.

### Named volume pilot

For apps that only accept mounted volumes, `scripts/start-named-volume.sh`
can expose an existing SMB mount as a separate, read-only volume with a custom
name. Use rclone 1.76.0 and run the script with the SMB mount path and the
desired volume name. It uses a localhost NFS connection and runs in the
foreground. Test that your app lists the named volume and can read the expected
files. Use the displayed unmount command after closing files on the volume.

Each share carries a **Finder favorite** preference of Follow General, Always
or Never, and the general setting in the General tab decides what Follow
General means. Setting a share to Always or Never overrides that default. The
manual Add to Finder Favorites action is always available and ignores both.

## Sleep Mode

ShareBeacon respects the Mac's sleep mode. When the system begins sleeping it
pauses all share monitoring, cancels in-flight mount operations, and starts no
new reconnection attempts. After the Mac wakes it resumes automatically, waits
a short network grace period so the connection is ready, and then reconnects
shares that are configured to mount automatically. ShareBeacon never keeps the
Mac awake or blocks it from sleeping.

## Credits

ShareBeacon is an independent project derived from
[othyn/macos-jockey](https://github.com/othyn/macos-jockey), originally created
by Ben Tindall.

- Ben Tindall ([@othyn](https://github.com/othyn)): original Jockey for macOS author
- Valentine Ubani Mayaki ([@valmayaki](https://github.com/valmayaki)): security-focused fork and mount-manager improvements
- Joerg Mattiello ([@mjoe](https://github.com/mjoe)): ShareBeacon maintainer and further development
- ampire5 ([@ampire5](https://github.com/ampire5)): menu panel concept that became the 1.0 panel

## License

MIT. See [LICENSE](LICENSE).
