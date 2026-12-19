# PaperTree for Android

A personal, read-only companion to the Mac library. Open the same Google Drive folder on a phone or tablet. The Android app stores downloads, reading positions and search data on each device.

## Build and sign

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
4. Keep the same signing identity for upgrades. Increase `versionCode` for each distributed build. The Android workflow builds a debug APK on the runner without publishing it. Mac releases remain separate.

## Connect Google Drive

Use a device with Google Play services and the Google account that can access your library. For [Google Personal mode](https://support.google.com/cloud/answer/15544987?hl=en), only the project's creator can authorize the app. This mode is permanent for a project.

1. Visit [Google Cloud personal setup](https://console.cloud.google.com/auth/overview/personal) and create a dedicated personal project. Enable the [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com).
2. Create an Android OAuth client with package `io.github.x7qiu.papertree` and the SHA-1 from `./private-build.sh --fingerprint`. A local debug build needs a different client with the SHA-1 from `./gradlew signingReport`. No client secret belongs in the app.
3. Tap **Connect Google Drive**. Grant [read access](https://developers.google.com/workspace/drive/api/guides/api-specific-auth). Google grants access across Drive. PaperTree browses My Drive folders and limits file downloads to the selected library. It uses GET requests and never uploads a file.
4. Choose the folder containing `Papers`. Do not select the `Papers` subfolder. Wait for the first refresh. To change libraries or reconnect, use the overflow menu.

If the account is managed by an organization, its administrator may restrict Drive access. If authorization fails, check the account, package name, signing fingerprint, and API enablement first.

## Read offline

- Search details and notes after the first sync. Use **Filter** to narrow by tag, collection, year or venue. Search matches word prefixes. PDF and highlight results cover indexed downloads. A scanned PDF needs a text layer for text search.
- Select a paper and choose **Download and read**. Tap a matching page to jump directly to it. Pinch or double-tap to zoom and tap once to hide the reader controls.
- Open **Notes** beside the PDF in wide windows. Narrow windows show notes on a separate screen. Notes are read-only and use local PNG attachments.
- Downloads remain until **Remove download**, app data removal or uninstall. Removing a download preserves the paper details, notes and last page. The Mac and other devices are unaffected.
- Refresh on app open or pull down in the library. While the app is active, newer PDFs replace saved PDFs over Wi-Fi after successful verification and indexing. On cellular, use **Download now** to update manually. The first download of a paper uses the current connection.
- Changing libraries hides prior results. A paper removed or trashed on the Mac is hidden after sync. Saved copies stay local. No history, account tokens or page positions are written to the shared folder.

## Verification

Run the JVM tests against the [shared records](../docs/fixtures) and a synthetic seven-page PDF. They cover paginated GET requests, missing or conflicting records, highlight search, failed replacements, retained progress and offline search.

For a device check, use a small test library with an embedded highlight on page 7. Verify the OPPO phone and Galaxy tablet can find that page, reopen offline and maintain separate positions. On the tablet toggle the notes panel and rotate. Edit the highlight on the Mac, interrupt a Wi-Fi refresh, then retry. Verify the old PDF remains readable until its replacement is indexed. Check that opening a document on Android leaves its Drive revisions unchanged.

The reader uses Jetpack Compose, Room, Android PdfRenderer, PDFBox-Android, Markwon, OkHttp and Google Play services. See the [dependency declarations](app/build.gradle.kts) for versions.
