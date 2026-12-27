# PaperTree for Android

[PaperTree](../README.md) · [Build and sign](#build-and-sign) · [Connect Drive](#connect-google-drive) · [Update](#check-for-updates-on-android) · [Refresh](#refresh-the-library)

A personal, read-only companion to the Mac library. Open the same Google Drive folder on a phone or tablet. The Android app stores downloads, reading positions and search data on each device.

<img src="screenshots/library-light.png" alt="Phone in light mode with color-coded tags and Download All" width="24%"> <img src="screenshots/library-dark.png" alt="Tablet in dark mode with the selected paper and its notes action" width="73%">

These previews use sample records. A blue check marks a saved PDF. A gold document icon indicates notes.

## Android 1.5.0

Star a paper on your Mac. After Drive syncs, open **Collections & filters → Favourites** on Android. The count excludes Trash. Search within the list, even offline. Change stars on the Mac.

**Upgrading from an earlier version?** Install over the existing app. Open it online and let the first refresh finish. PaperTree reads the missing star information once. Your saved PDFs and reading positions stay on the device. You can keep reading during the refresh.

<table>
<tr>
<td width="38%"><img src="screenshots/highlight.png" alt="Sample PDF page with the sentence below a bar chart highlighted in yellow"></td>
<td valign="top">
<h3>Read annotations</h3>
<p>Highlights, underlines, strikeouts and ink appear on the page. Small markers indicate text comments.</p>
<p>Tap the page counter to read <strong>Highlights and comments by page</strong>. Tap an entry to jump to it.</p>
<p>Save edits into the library PDF on your Mac. Let Drive finish syncing. Close the paper on Android and refresh over Wi-Fi. If you see <strong>Update available</strong>, tap <strong>Download now</strong>.</p>
<p>Marks stored only inside another viewer stay in that viewer.</p>
</td>
</tr>
</table>

## Download All

Tap **Download All** beside the paper count. This saves missing PDFs from the entire active library, even during a search or while browsing a collection. It skips Trash, records without a PDF, and existing local copies. It leaves the files in Drive unchanged.

**Wi-Fi only** is on by default. Clear it to use mobile data. Keep the app open during a large transfer. The progress bar shows the current paper and **Cancel** stops the batch. To resume after an interruption, tap **Download All** again. Completed files stay on this device. If an individual PDF fails, PaperTree continues with the others and reports the failure count.

## Build and sign

The Android reader is a personal build for Android 8.0 or later with Google Play services. Use your own signing key and [Android OAuth client](#connect-google-drive). Keep the APK private.

Open this directory in Android Studio. Set the Gradle JDK to **17**. Install Android SDK Platform 35, Build Tools 35.0.0 and platform tools through the SDK Manager. On an Apple Silicon Mac with Homebrew's OpenJDK 17 and command-line tools, the equivalent setup from this directory is

```sh
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
export ANDROID_HOME="$HOME/Library/Android/sdk"
sdkmanager --sdk_root="$ANDROID_HOME" 'platforms;android-35' 'build-tools;35.0.0' platform-tools
./gradlew testDebugUnitTest lintDebug assembleDebug
```

Review the SDK agreement when prompted. The debug build uses the debug certificate. Use the signed private build for an installation you intend to keep.

1. Run `./private-build.sh --fingerprint` to check your existing key. **Only on a new setup**, use `./private-build.sh --create-key` once. The default private directory is `~/Library/Application Support/PaperTree Android/`. Set `PAPERTREE_SIGNING_DIR` to choose a different private directory before creating a key.
2. Securely back up both `reader.p12` and `password`. They are stored together with owner-only permissions. Anyone with both files can sign updates. Keep them outside your repository and library.
3. Run `./private-build.sh` to test, lint, build, sign, and verify the APK. Install `builds/PaperTree.apk` from the private directory on each device. For USB debugging, use `"$ANDROID_HOME/platform-tools/adb" install -r "$HOME/Library/Application Support/PaperTree Android/builds/PaperTree.apk"` with one authorized device connected.
4. Keep the same signing identity for upgrades. Increase both `versionCode` and the three-part `versionName` for each release. The Android workflow builds a debug APK on the runner without publishing it. Mac releases remain separate.

## Check for Updates on Android

Install version 1.2.0 or later once over your previous version. Keep the existing app installed to preserve downloads and reading positions.

1. On the Mac, use option 3 in the helper below to place a signed release in **My Drive → PaperTree Updates**. Keep this folder private and separate from the paper library. Wait for Drive to finish syncing.
2. In the Android library, open **⋮ → Check for Updates**. The same button is available on the welcome screen. The check reads file metadata using your existing read-only Drive authorization. It does not switch libraries or download an APK automatically.
3. Choose **Download** to fetch the newer release, then **Install update**. If prompted, open Android settings to allow installs from PaperTree. Return to the app and confirm the update in Android’s installer. You can turn the permission off afterward.

The updater looks for a single folder named `PaperTree Updates` directly under My Drive and ignores shortcuts. It compares `PaperTree-X.Y.Z.apk` filenames numerically. The APK must match Drive's SHA-256 and file size, the expected package and version name, and the installed signing certificate. Its Android version code must increase. The installer receives a temporary read grant for the downloaded APK only. Duplicate latest versions or failed checks stop the update. If the app closes during permission setup, check again after returning.

## Update a phone or tablet from the Mac

After building, double-click [Update PaperTree.command](<Update PaperTree.command>) in Finder. The helper verifies the package and signing certificate before offering the following options. After upgrading from 1.0, refresh once while online to get collection IDs and the folder tree.

1. **USB or paired Wi-Fi.** Enable debugging on the device, authorize this Mac, and select the device number in the helper. It runs `adb install -r` on that device only.
2. **Pair with a code.** Put both devices on the same trusted Wi-Fi. On Android 11 or later, open **Developer options → Wireless debugging → Pair device with pairing code**. Keep the popup open. Enter its **IP address and port** in the Mac helper, then enter the six-digit code at the ADB prompt. If the tablet is already listed as paired, use option 1 instead.
3. **Drive for desktop.** To avoid enabling debugging, choose this option and confirm the copy. The helper places only the signed APK in **My Drive → PaperTree Updates**. For the first install, open the APK in Drive on the device. For later builds, use **⋮ → Check for Updates** in PaperTree. This option requires one local Google Drive account.
4. **QR pairing** appears when supported. Scan the code using **Pair device with QR code**. If discovery stalls, the helper switches to option 2 after 45 seconds.

If pairing succeeds but the tablet does not appear automatically, enter **IP address & port** from the main Wireless debugging screen. This connection port differs from the short-lived pairing port. If both devices are on the same trusted network and the Mac cannot connect, check Terminal’s Local Network access in macOS Privacy & Security. A guest network may prevent devices from reaching one another. Turn debugging off when finished. See [Android’s wireless debugging instructions](https://developer.android.com/tools/adb#connect-to-a-device-over-wi-fi).

If Android shows `172.19.0.1`, it may be showing [Clash Meta’s VPN address](https://github.com/MetaCubeX/ClashMetaForAndroid/blob/main/service/src/main/java/com/github/kr328/clash/service/TunService.kt#L215). Note the tablet’s Wi-Fi IPv4 address in its connected network settings before opening the pairing popup. The helper asks for that address and keeps the displayed port. Use a fresh pairing code if you reopen the popup.

Only the Mac helper publishes APKs. The Android reader requests permission to launch Android's installer. It has no Drive write permissions.

## Connect Google Drive

Use a device with Google Play services and the Google account that can access your library. For [Google Personal mode](https://support.google.com/cloud/answer/15544987?hl=en), only the project's creator can authorize the app. This mode is permanent for a project.

1. Visit [Google Cloud personal setup](https://console.cloud.google.com/auth/overview/personal) and create a dedicated personal project. Enable the [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com).
2. Create an Android OAuth client with package `io.github.x7qiu.papertree` and the SHA-1 from `./private-build.sh --fingerprint`. A local debug build needs a different client with the SHA-1 from `./gradlew signingReport`. No client secret belongs in the app.
3. Tap **Connect Google Drive**. Grant [read access](https://developers.google.com/workspace/drive/api/guides/api-specific-auth). Google grants access across Drive. PaperTree browses My Drive folders, reads the chosen library, and checks the separate updates folder on request. It uses GET requests and never uploads a file.
4. Choose the folder containing `Papers`. Do not select the `Papers` subfolder. Wait for the first refresh. To change libraries or reconnect, use the overflow menu.

If the account is managed by an organization, its administrator may restrict Drive access. If authorization fails, check the account, package name, signing fingerprint, and API enablement first.

## Refresh the library

PaperTree displays the local library while Drive is responding. You can search, open notes and read saved PDFs during a refresh. The first sync records Drive IDs so later checks can skip unchanged papers.

- **Automatic check.** When PaperTree comes to the foreground, it skips the library check if the last successful refresh was less than five minutes ago.
- **Refresh icon or pull down.** Check for changes immediately. A quiet library usually needs one Drive change page. PaperTree rechecks affected folders and updates collection names, tag ancestry and venue aliases locally.
- **⋮ → Full Refresh.** Ignore the saved change token and file stamps. Recheck all paper folders and reread metadata, notes, and referenced images. This keeps downloads and reading positions intact. **Download All** is a separate action.

The [Google Drive change feed](https://developers.google.com/workspace/drive/api/reference/rest/v3/changes/list) spans My Drive. PaperTree requests only file and parent IDs from it, discards unrelated changes, and saves a checkpoint per library on the device. It uses the same read-only scope. An interrupted check keeps the previous checkpoint. A rejected token triggers a fresh scan.

## Read offline

- Open **Collections & filters** to browse collections, Smart Collections, tags, venues, and years. Expand or collapse branches with the chevrons. A parent counts each paper once, even if it belongs to several children. Counts ignore temporary searches and exclude Trash.
- Search details and notes after the first sync. Search matches word prefixes. PDF and highlight results, including Smart Collection totals, cover indexed downloads. Android uses its own local search engine, so saved text searches can differ from the Mac.
- Tap a citation in a note to preview the paper and open its PDF or notes. Use the tabs to switch between notes. In the cited paper’s details, **Referenced in Notes** groups mentions by source paper. Tap an excerpt to scroll to the highlighted paragraph. This section appears only when another active paper’s note links to it.
- Change **Appearance** in the overflow menu to follow the system or select light or dark mode.
- Select a paper and choose **Download and read**. Tap a matching page to jump directly to it. Pinch or double-tap to zoom and tap once to hide the reader controls.
- Open **Notes** beside the PDF in wide windows. Narrow windows show notes on a separate screen. Notes are read-only and use local PNG attachments.
- Downloads remain until **Remove download**, app data removal or uninstall. Removing a download preserves the paper details, notes and last page. The Mac and other devices are unaffected.
- While the app is active, newer PDFs replace saved PDFs over Wi-Fi after successful verification and indexing. On cellular, use **Download now** to update manually. The first download of a paper uses the current connection.
- Changing libraries hides prior results. A paper removed or trashed on the Mac is hidden after sync. Saved copies stay local. No history, account tokens or page positions are written to the shared folder.

## Verification

Run the JVM tests against the [shared records](../docs/fixtures) and a synthetic seven-page PDF. They cover paginated GET requests, missing or conflicting records, favourite changes, upgrades, annotation alignment on cropped and rotated pages, highlight search, failed replacements, retained progress and offline search.

For a device check, use a small test library with an embedded highlight on page 7. Star the paper on the Mac. On a phone and tablet, check the Favourites count, find the highlight on the page, reopen offline and verify that each device remembers its own position. On the tablet toggle the notes panel and rotate. Edit the highlight on the Mac, interrupt a Wi-Fi refresh, then retry. Verify the old PDF remains readable until its replacement is indexed. Check that opening a document on Android leaves its Drive revisions unchanged.

The reader uses Jetpack Compose, Room, Android PdfRenderer, PDFBox-Android, Markwon, OkHttp and Google Play services. See the [dependency declarations](app/build.gradle.kts) for versions.
