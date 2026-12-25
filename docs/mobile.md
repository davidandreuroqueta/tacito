# The phone app

`mobile/` is a native iOS and Android app made with Expo. It records an in-person conversation, transcribes it on the
phone and hands it to Tácito on your computer. It has no account, no server and no telemetry: a meeting leaves the
phone only when you share it or send it.

![Recording, summary, transcript and the list of meetings on an iPhone](images/mobile.webp)

## Install it

- **Android 10 or later:** download `tacito-android-1.0.0.apk` from
  [the 0.5.0 release](https://github.com/davidandreuroqueta/tacito/releases/tag/v0.5.0) and open it on the phone.
  Android asks you to allow the installation from your browser. An app installed this way does not update by itself.
- **iPhone:** it is on its way to the App Store. Until then, [build it](#build-and-test) with Xcode.

## The path of a meeting

1. **Record.** Press Record, put the phone on the table and write notes; each line keeps its minute, and "Mark" leaves
   a star at a moment that matters. Nothing records until you press Record. The screen can be locked: on an iPhone the
   locked screen and the Dynamic Island show the recording, with Pause and Finish; on Android, a notice shows the time.
2. **Transcribe.** When you finish, the phone transcribes the audio itself. The first time it downloads the
   transcriber (356 MB).
3. **Read it.** An iPhone with Apple Intelligence writes a summary with decisions and tasks. The transcript follows
   the audio, and the search looks in titles, notes and words.
4. **Send it.** "Send to my computer" shares one `.tacito` file through the share sheet (AirDrop, OneDrive, mail...).
   The text, a Markdown file and the audio can be shared too.
5. **On the computer.** Open the file: see [On the Mac](#on-the-mac). On Linux and Windows,
   `python -m tacito import <meeting.tacito> --process` does the same from a terminal. It becomes a meeting like any
   other: with the audio, Tácito transcribes again and separates the voices. Importing the same file twice gives the
   same meeting.

A file, and not pasted text, because it keeps the date, the project, the notes with their minutes and the audio, and
because the voices can then be separated on the computer. "Copy text" remains for pasting the transcript anywhere.

### On the Mac

Double click the `.tacito` file, accept it from AirDrop, drop it on the window of Tácito, or choose "Import a meeting
from the phone…" in the menu (⌘O in the window). Several files at once are imported one after the other.

The window says which file it is importing. At the end it opens the meeting, or shows the list when there are several,
and the meeting waits its turn to be transcribed and summarized. If a meeting was already in Tácito, it says so and
opens the one you have. If a file is not a meeting from the phone, is damaged or cannot be read, it says which one and
imports the others. Without the pipeline installed, nothing is imported and it says what is missing.

The app only accepts the extension and hands the file to the `import` command, which checks what is inside: a file that
someone sends you is not trusted.

## Ways to start a recording

- The Record button. On an iPhone it is in sight from every tab; on Android it is at the top of the meetings.
- On an iPhone, "Record a conversation" in Shortcuts, which can go on the Action button, or "Record with Tácito" to
  Siri. Both open the app and start to record, because asking for it by name is pressing Record. A request older than
  15 seconds is dropped, so nothing starts later on its own.
- A link can open the recording that is running, never start one.

## Audio from other apps

"Import audio" takes a file from Files; an audio file can also be opened with Tácito from another app. It is converted
to the format of the recordings (16 kHz, mono) and treated like one. Tácito opens only the copies the system makes for
it, not any path another app asks for.

## The summary on the phone

It uses the language model that comes with iOS 26 on phones with Apple Intelligence (`modules/on-device-writer`).
The model reads little at a time, so the transcript goes in parts of 6,000 characters: from each one it takes points,
decisions and tasks, and then it writes the title and the overview from them and from your notes. It is shorter and
less reliable than the summary of the computer, and the app says so. It stays on the phone: the `.tacito` file does not
carry it, and the computer writes its own.

On Android and on other iPhones the app offers to send the meeting to the computer instead.

## Deleting

A deleted meeting goes to Settings, Recently deleted, for 30 days. "Delete now" and the end of the 30 days remove its
audio, notes, transcript, summary and temporary copies. What you already shared stays where it is.

By default the backup of the phone leaves the meetings out. Settings, iCloud backup, includes them.

## Why it does not record Teams calls

A phone does not let one app record the call of another:

- **Android** lets an app capture only sounds marked as media, game or unknown. Call audio is none of them
  ([playback capture](https://developer.android.com/media/platform/av-capture)). During a call the microphone belongs
  to the call, unless the other app is an accessibility service or comes with the system
  ([sharing audio input](https://developer.android.com/media/platform/sharing-audio-input)).
- **iOS** has no public way to record the call of another app, and a call interrupts the recording of the others
  ([interruptions](https://developer.apple.com/documentation/avfaudio/handling-audio-interruptions)).

For a Teams meeting, record it with Tácito on the computer or with the recording of Teams itself. If a call arrives
while the phone records, the recording pauses and the app offers to go on.

## Transcription on the phone

The engine is `whisper.rn` with Parakeet TDT 0.6B v3 in 4 bits: one file of 355,615,679 bytes from Hugging Face,
pinned to a revision and checked with its SHA-256. The model's authors publish a word error rate of 4.39 % on Spanish
audiobooks, against 4.89 % for `whisper-large-v3` ([paper](https://arxiv.org/abs/2509.14128)). An audiobook is easier
than a room with several people.

- The phone does not separate voices. The computer does, when the file carries the audio.
- Transcription runs with the app open. It stops when you leave and goes on when you return.
- Speed, battery and memory on real phones are not measured yet. On a Linux computer the engine used about 780 MB of
  memory.

## SharePoint

The phone writes the same file, in the same path, as the [`sharepoint` plugin](../plugins/sharepoint/README.md):
`<your name>/<YYYY-MM>/<YYYY-MM-DD HHMM> <title>.md` inside the folder of the project. A sample shared by both test
suites checks it. Nothing is sent on its own, and notes and audio are never sent there.

It talks to Microsoft Graph with the account of the person (authorization code with PKCE), without a server or a
client secret. The public app has no registration, so it does not show SharePoint: "Share as Markdown" gives that same
file, to save it in the folder with OneDrive.

### Register the app, once per organisation

Someone who can register applications does this in the Microsoft Entra admin center:

1. App registrations, New registration. Name `Tácito`, accounts in this organisational directory only.
2. Authentication, Add a platform, Mobile and desktop applications, with the redirect URI `tacito://auth`. Set "Allow
   public client flows" to Yes. Create no secret.
3. API permissions, Microsoft Graph, Delegated: `Files.ReadWrite.All`, `offline_access`, `openid` and `profile`.
4. An administrator presses "Grant admin consent". Microsoft's default policy does not let people accept
   `Files.ReadWrite.All` by themselves
   ([consent policies](https://learn.microsoft.com/en-us/entra/identity/enterprise-apps/manage-app-consent-policies)).
5. Put the application (client) id and the directory (tenant) id in `extra.microsoft` of `mobile/app.json` and build
   the app again. They are not secrets.

The permission is delegated: the app reaches only what the signed-in person can already open. `Sites.Selected` is
narrower, but an administrator has to grant each site
([selected permissions](https://learn.microsoft.com/en-us/graph/permissions-selected-overview)).

## Build and test

Node 24 and the Expo SDK 58. From `mobile/`:

```
npm ci
npm run check
npm run lint
npm run coverage
npx expo run:android
npx expo run:ios
```

The app has native code (`whisper.rn`, `modules/`, `app-intents/` and the Live Activity), so it does not run in Expo
Go. iOS needs a Mac with Xcode 27.2 or an EAS build; `eas.json` holds the profiles. `npx expo start --web` shows the
interface with invented meetings; there, nothing is recorded or transcribed.

## Screenshots of the App Store

`scripts/compose-store-screenshots.py` paints the eight screenshots of each language, 1320 × 2868 pixels, in
`mobile/store/app-store/`. The background, the wave and the phones are one long strip (`mobile/store/strip.html`), and
each screenshot is a window on it, so that they join when the store shows them side by side. It needs a Mac with Google
Chrome; `pyoxipng` halves the files without changing a pixel:

```
uv run --with pyoxipng python scripts/compose-store-screenshots.py
```

- `mobile/store/captions.json` has the texts. The sentence on the card is read from the sample meetings of the app.
- `mobile/store/screens/` has the screens, taken with `xcrun simctl io <device> screenshot` on an iPhone 18 Pro Max
  with invented meetings and the status bar at 9:41.
- The simulator records the real microphone of the Mac. To take the recording screen, build the app with
  `src/recording/device.web.ts` in place of `src/recording/device.ts`, and do not commit that change.

**Pending for the next version in the App Store** (25 December 2026): these eight screenshots of each language are not
uploaded. The screenshots of a published version cannot be changed, so they go up with the next build: create the version in
App Store Connect, delete the six old ones and add the eight in order, in Spanish and in English.

## State

| Piece | State |
|---|---|
| Record, pause, notes, recovery after the app is killed | Works in the simulator of iOS 27.3 with an invented voice, and in the Android emulator |
| Marks, search, player, swipe actions, projects, recently deleted | Works in the simulator, in Spanish and English, light and dark |
| Locked screen and Dynamic Island while recording | The card and the island show and follow the recording; Pause, Resume and Finish work from the island. The buttons of the locked screen are not tried on a real iPhone |
| Download of the transcriber and transcription | Works in the simulator and in the Android emulator |
| Audio imported from Files or shared from another app | Works in the simulator and in the Android emulator; it takes the name of the file |
| "Record a conversation" in Shortcuts | Works in the simulator, also with the app closed. Siri and the Action button run the same action and are not tried on a real iPhone |
| Summary on the phone | Written and tested apart; the simulator does not have the whole model of Apple |
| Layout | Checked on an iPhone SE, an iPhone 18 Pro and a folding iPhone, whose clock and buttons go in a bar on the right |
| `.tacito` file and its import on the computer | Works, with files made by both apps |
| Opening a `.tacito` file on the Mac: double click, AirDrop, drop on the window, menu | Written; the import and its messages are tried with invented files, the double click, AirDrop and the drop need the installed app and are not tried yet |
| Opening a `.tacito` file with a double click on Linux and Windows | Not done; there it is the `import` command |
| SharePoint from the phone | Written and tested against a fake Graph; needs the registration above to try it for real |
| Real phones, calls that interrupt, battery | Not tried |
