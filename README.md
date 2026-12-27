# Aegis

Turns a course folder in Google Drive into a study app for Android and Windows.

- **In order.** Paste the folder link once. Aegis reads every subfolder and
  sorts the lessons the way a person would (2 before 10, introductions first).
  Hold a course to move it.
- **One next step.** *Learn* always shows the next lesson, your daily goal and
  the day you will be finished.
- **Notes with a time.** Write next to the video; tap a note to go back to that
  moment.
- **Review.** Write a question after a lesson. It comes back after 1, 3, 7, 16,
  35 and 90 days, and starts again when you forgot it.
- **Offline.** Download one lesson or a whole course. Downloads continue where
  they stopped.
- Handouts sit next to the videos of their lesson, also when the course keeps
  them in separate folders. Archives and exported chats stay out of the way.
- Videos, audio, PDFs and pictures open in the app. Other files open in Google
  Drive.
- Files that Google does not show to others are missing. Aegis tells you when
  the numbering of a lesson has gaps.

The app contains no course material. It reads your folder from Google Drive.

## Install

Open the newest run under **Actions** and download the file under *Artifacts*.

**Android** (`aegis-android`): unzip it and open `app-release.apk`.

**Windows** (`aegis-windows`): choose *Extract all*, keep the files together and
open `aegis.exe`. The app is not signed with a paid certificate, so Windows may
show "Windows protected your PC". Choose **More info**, then **Run anyway**.

## Add your course

In Google Drive, open the menu of the folder, choose **Copy link**, and paste it
in Aegis. A folder shared with "Anyone with the link" needs no account.

Shared lessons play in Google's own web player inside Aegis, which needs no
account. Downloads through a shared link are limited by Google: when it pauses
them, watch online, try again the next day, or connect your account as described
below.

On Windows the web player needs Microsoft's WebView2, which Windows 11 has. On
Windows 10 it may have to be
[installed](https://developer.microsoft.com/microsoft-edge/webview2/).

## Connect your Google account (once)

Google requires each app to have its own client ID. It is free.

1. In the [Google Cloud Console](https://console.cloud.google.com/projectcreate),
   create a project.
2. [Enable the Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com)
   for it.
3. Open [Google Auth Platform](https://console.cloud.google.com/auth/overview),
   press **Get started**, and choose **External** as the audience.
4. Under **Audience**, press **Publish app**. If you leave it in testing, you
   must add yourself as a test user, and Google signs you out every 7 days.
5. Under **Clients**, create a client of type **Desktop app** and download its
   JSON file. Use this same client on your PC and on Android.
6. In Aegis, open the menu on **Learn**, choose **Google account**, paste the whole content of the JSON file
   into the first field, save, and sign in.

Google shows "Google hasn't verified this app", because the app is your own.
Choose **Advanced**, then **Go to Aegis**. Keep the Google Drive box ticked.

Aegis asks for read-only access. The sign-in is kept in the secure storage of
your device. Do not commit the JSON file to this repository.

## Your data

Progress, notes and questions stay on the device. **Copy backup** in the menu on
*Learn* copies them as text, and **Restore a backup** adds them on another
device. Uninstalling the app deletes them together with the downloads, so make a
backup first.

Downloads are in `Downloads\Aegis` on Windows, and in the app's own storage on
Android. On Android, keep Aegis open while it downloads.

## Build

```
flutter build apk --release
flutter build windows --release
```

GitHub Actions builds both on every push.

Without a permanent signing key, each APK gets a different one, and Android
refuses to install it over the old version. To avoid that, create a key once and
keep it safe:

```
keytool -genkeypair -keystore aegis.keystore -alias aegis -keyalg RSA -keysize 2048 -validity 10000
```

Then add two repository secrets under **Settings → Secrets and variables →
Actions**: `AEGIS_KEYSTORE_BASE64` (the file as base64) and
`AEGIS_KEYSTORE_PASSWORD`. Never commit the key itself.
