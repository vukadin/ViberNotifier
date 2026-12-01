# Viber Notifier

A macOS menu bar app that mirrors the Rakuten Viber desktop app’s Dock badge. The red badge shows single-digit counts and displays `9+` for larger counts.

## Requirements

- macOS 12 or later
- The Rakuten Viber desktop app
- Xcode to build from source

## Build

From the project folder, run:

```sh
./scripts/build-viber-notifier.sh
```

You can also open `ViberNotifier.xcodeproj` in Xcode and select the **Viber Notifier** scheme. Xcode resolves Swift Package Manager dependencies on the first build. The project currently fetches SwiftUI-Introspect over GitHub SSH.

The script creates `dist/Viber Notifier.app` and `dist/Viber Notifier.zip`. It signs the app ad hoc for local use. `dist/` is ignored by Git.

## Install and use

1. Move `Viber Notifier.app` to Applications and open it.
2. Right-click the menu bar icon to check badge access. If it says **Cannot read the Dock badge**, choose **Set Up Badge Access…**. In System Settings, grant access to **Dock** if macOS offers a choice of specific apps. Dock-only access depends on your macOS version and must be verified by seeing the badge update. If Dock-only access is unavailable, you can manually enable broader **Accessibility** access for **Viber Notifier**. On some macOS versions this pane is called **Device Control and Data Access**.
3. In Viber, turn on **Settings → Notifications → Show notification effects → Unread badge**.

Click the menu bar icon to open Rakuten Viber. Right-click or Option-click for monitoring status, Quit, and setup guidance when Dock reads fail. Opening Viber needs no Accessibility permission, and the app does not request broad access at launch. It reads the Dock’s badge data and does not control Viber’s windows.

Monitoring retries automatically after access changes and Dock restarts. A failed read clears the displayed count and keeps the launch shortcut visible. If Viber is missing from the Dock, open Viber first. If an updated build loses access, re-add the installed app in System Settings. The app cannot grant or narrow macOS permissions itself.

## Credits

Based on [Doll](https://github.com/xiaogdgenuine/Doll) by xiaogdgenuine and contributors. This project uses artwork from the installed Rakuten Viber app. Review [Viber’s Terms of Service](https://www.viber.com/en/terms/viber-terms-use/) before sharing a build or the assets.
