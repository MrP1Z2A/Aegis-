# Aegis

Watch and download your Google Drive videos on Windows and Android, without
opening the Google Drive site.

- Paste a Google Drive link and choose **Watch now** or **Download**
- Sign in to browse and search My Drive and files shared with you
- Downloads can be paused and continue where they stopped, also after a restart
- Playback continues where you stopped; subtitles, audio track and speed
  can be changed

Links shared with "Anyone with the link" work straight away. Your private files
need the one-time setup below.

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
   JSON file. Use this same client on Windows and on Android.
6. In Aegis, open **Google Drive**, paste the whole content of the JSON file
   into the first field, save, and sign in.

Google shows "Google hasn't verified this app", because the app is your own.
Choose **Advanced**, then **Go to Aegis**. Keep the Google Drive box ticked.

Aegis asks for read-only access. The sign-in is kept in the secure storage of
your device. Do not commit the JSON file to this repository.

## Where downloads are

- Windows: `Downloads\Aegis`
- Android: in the app's own storage. Uninstalling the app deletes them.

On Android, keep Aegis open while it downloads. If Android stops it in the
background, press continue and it carries on from the same place.

## Build

```
flutter build windows --release
flutter build apk --release
```

Both are also built by GitHub Actions on every push: open the run under
**Actions** and download `aegis-android` or `aegis-windows`.

The APK is signed with a debug key, which differs between build machines.
Android then refuses to install a new build over an old one until you uninstall
the old one, which deletes its downloads. Add your own signing key in
`android/app/build.gradle.kts` to avoid that.
