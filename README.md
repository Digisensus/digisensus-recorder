# Digisensus Recorder: free call recorder and AI meeting notes for Mac

**A free, open source call recorder and bot-free AI meeting note taker for Mac.** Record Zoom, Google Meet, Microsoft Teams, FaceTime, WhatsApp and phone calls with no bot joining the meeting, then get transcripts that show who said what and AI meeting notes with the decisions and next steps. In a meeting with several participants each speaker is told apart, and you can give them names.

Recordings stay on your Mac. An open source alternative to Granola, Otter.ai and Fireflies, made by [Digisensus.com](https://digisensus.com). Digisensus Recorder is also available [for Windows](https://github.com/Digisensus/digisensus-recorder-windows).

![Digisensus Recorder, a call recorder for Mac: a day of recorded calls with AI meeting notes for a Google Meet call](docs/screenshots/main-day.png)

<table>
  <tr>
    <td><img src="docs/screenshots/main-transcript.png" alt="Call transcript on Mac that shows who said what, split into you and them, with timestamps"></td>
    <td><img src="docs/screenshots/main-all.png" alt="All recorded Zoom, Meet, Teams and phone calls, filtered by app and tag, with a searchable transcript archive"></td>
  </tr>
  <tr>
    <td align="center">Transcripts that show who said what</td>
    <td align="center">Every call in one place, searchable</td>
  </tr>
</table>

<table>
  <tr>
    <td><img src="docs/screenshots/decisions.png" alt="Decisions from a call, each with who suggested it, who agreed and a link to the moment in the recording"></td>
    <td><img src="docs/screenshots/action-items.png" alt="Action items from a call as a checklist with owner and due date, filtered by you or them, ready to send to Reminders, Things or OmniFocus"></td>
  </tr>
  <tr>
    <td align="center">Decisions, with who suggested and who agreed</td>
    <td align="center">Action items to tick off or send to your to-do app</td>
  </tr>
</table>

<table>
  <tr>
    <td><img src="docs/screenshots/speakers.png" alt="Meeting transcript with several participants: each speaker is identified, Anna is named and Speaker 2 is being given a name"></td>
    <td><img src="docs/screenshots/transcript-search.png" alt="Search inside a call transcript: three matches highlighted, with the speakers' names beside each line"></td>
  </tr>
  <tr>
    <td align="center">Meetings: every speaker told apart, with names you set</td>
    <td align="center">Search inside a transcript</td>
  </tr>
</table>

<table>
  <tr>
    <td><img src="docs/screenshots/language.png" alt="Choose your language: the call recorder in 25 languages, including English, Deutsch, Español, Français, Lietuvių, Polski, Русский, 日本語 and 简体中文"></td>
    <td><img src="docs/screenshots/onboarding.png" alt="Record any call on your Mac: iPhone calls, FaceTime, WhatsApp, Zoom, Google Meet, Teams and Slack"></td>
  </tr>
  <tr>
    <td align="center">In 25 languages</td>
    <td align="center">Works with the apps you call from</td>
  </tr>
</table>

<p align="center"><img src="docs/screenshots/menu-bar.png" alt="Menu bar call recorder with auto-record and recent calls" width="300"><br>One click from the menu bar</p>

**[Download for Mac](https://recorder.digisensus.com/download)** (macOS 15 Sequoia or later). The app is signed and notarized by Apple and keeps itself up to date. Or install it with [Homebrew](https://brew.sh):

```sh
brew install --cask digisensus/tap/digisensus-recorder
```

## See it in action

**Set up in about a minute:** permissions, a quick audio test, and optional transcripts and summaries.

https://github.com/user-attachments/assets/09237593-5e3f-405d-b677-9eb6db4e3bd5

**Google Meet call:** recording starts by itself, notes during the call, then the transcript and summary.

https://github.com/user-attachments/assets/2840fe3f-1180-4576-b7a5-54db56f29763

**FaceTime call:**

https://github.com/user-attachments/assets/6628e966-04f4-4b83-864c-18f68d35b5ec

**iPhone call via Continuity:**

https://github.com/user-attachments/assets/66f937bb-d9b9-419b-8b79-15def55f4e2a

## What it does

- **Records any call.** Zoom, Google Meet, Microsoft Teams, FaceTime, WhatsApp, Viber, Telegram, Slack and any other app, plus iPhone phone calls answered on your Mac through Continuity. Your microphone and the other side are kept as separate channels, so transcripts know who said what. When several people speak on the other side, a transcript made by Digisensus tells them apart as Speaker 1, Speaker 2 and so on, and you can give each of them a name.
- **No meeting bot.** It records the audio on your Mac, so no notetaker joins the call, nobody sees an extra participant, and it works for any call, not just scheduled meetings.
- **Starts and stops with your call.** Auto-record begins when a call starts and ends when you hang up, with a banner and a Stop button so you always know. Nothing is captured between calls.
- **Records only the apps you want.** Known call apps are recorded, and the app asks once about any other app or website that uses the microphone. “Never record” is one click in the banner, and every choice is in Settings › General.
- **Private, on your Mac.** Audio only, never the screen. Recordings are Ogg Opus files in `~/Music/Digisensus Recorder`, and nothing is uploaded unless you choose to transcribe or to submit calls to your own endpoint.
- **Submit calls to your own system.** Settings › Submit Calls sends a call's audio file to any HTTP endpoint that takes uploads, by itself when the call ends or when you press Submit. You enter the address, an optional bearer token and your own JSON; `{{call_timestamp}}` becomes the start of the call (ISO 8601, with the time zone) and `{{app_name}}` the app or meeting service. The request is a `multipart/form-data` POST with the audio in a field you name (Ogg Opus, not a link), and the JSON either as a form field for each key (`metadata[app]`) or whole in one field. Each call carries an `Idempotency-Key` header, so your endpoint can recognise a repeated upload. It is off until you turn it on, and calls have no Submit button until then.
- **Transcription and AI meeting notes when you want them.** Summaries list the decisions with their reasons and the action items as a checklist of who does what by when, grouped by topic in long calls, like meeting minutes written for you. Send the action items to Reminders, Things or OmniFocus, or share them with any other to-do app. They also pick out the meetings and deadlines agreed in the call so you can add them to your calendar in one click. Try Digisensus on your first 3 calls with no sign-up and no email; after that it stays free, up to 3 hours of transcripts a day, once you sign in with your email (no password). Or use your own server (any OpenAI-compatible speech-to-text and chat server, such as Ollama or LM Studio), or a cloud AI provider with your own API key: OpenAI, Anthropic, Google Gemini, Mistral, Groq, Together AI, DeepSeek, xAI or OpenRouter. Or skip AI entirely.
- **In your language.** Digisensus transcribes calls in 100 languages and detects the language by itself. The app speaks 25 languages, from English, Spanish and Chinese to Lithuanian, and writes summaries, decisions and tasks in the language you choose, whatever language the call was in.
- **Organised.** Browse by day in the calendar, filter by app or tag, and search every transcript. Inside a call, search its transcript with ⌘F, and watch it follow the recording as it plays, with the spoken line highlighted. Each call has its own notes. Copy a transcript, or export it as plain text, Markdown, subtitles (SRT), a spreadsheet (CSV) or JSON.
- **Works with AI agents.** The bundled `recorder` command and its MCP server let Claude Code, Codex and other agents list, search, export and summarise recordings, and start or stop recording. Turn it on in Settings › Advanced. The command lives inside the app, at `Digisensus Recorder.app/Contents/MacOS/recorder`.

```sh
recorder status | start | stop | auto on|off
recorder list --from 2026-09-01 --transcribed
recorder search "pricing"
recorder show 42 | transcribe 42 | summarize 42
recorder set 42 --title "Budget call" --notes "Send the quote"
recorder export 42 markdown
recorder mcp        # Model Context Protocol server on stdin/stdout
```

## Permissions, and why each one is needed

Digisensus Recorder records audio and nothing else. The walkthrough asks for these permissions one by one, and none of them needs a restart: each one works the moment you allow it.

![The permissions step of the walkthrough: Microphone, System Audio Recording, Notifications and Browser meeting names, each explained, with a test button](docs/screenshots/permissions.png)

**Microphone · required.** Your side of the call. Without it there is nothing to record on your side, so recording stays off.

**System Audio Recording · required.** The other side of the call: the voice coming out of Zoom, Meet, FaceTime or whichever app you are in. macOS keeps this permission under Privacy & Security › Screen & System Audio Recording › System Audio Recording Only. Only the audio part is used; the app never captures your screen, and macOS enforces that. Without it, recording stays off.

**Notifications · recommended.** Messages from Digisensus, and a note when an AI agent starts a recording through the agent interface. The app's own banner tells you when a call starts and stops regardless, so without this permission you only miss those two.

**Browser meeting names · optional.** A call in a desktop app is named after the app: Zoom, Teams, FaceTime. A call in a browser tab looks like "Chrome" to macOS, because other apps cannot see a browser's window titles. To name it "Meet" or "Zoom" instead, the app can ask the browser for the addresses of its open tabs, only while a call is detected in that browser, and match them against a short list of meeting services: Meet, Zoom, Teams, Whereby, Jitsi, Webex, Slack and Discord. The same check keeps other websites out: a video or voice search is not a call, and for a website the app doesn't know, it asks. Only the name of the website using the microphone is kept, on your Mac, so that your answer is remembered. It works with Chrome, Edge, Brave, Arc and Safari, and macOS asks once per browser. The first recording from a browser without it offers it in the banner. Without it, browser calls are named after the browser, and one rule covers every website in that browser.

**Calendar · optional, write-only.** Asked the first time you add a meeting or deadline from a call summary to the Calendar on your Mac. The app can only add events, to your default calendar, and cannot read anything already in it. Without it, Add opens the event in the Calendar app for you to import instead. Adding to Google Calendar, Outlook.com, Outlook (Microsoft 365) or another app needs no permission: the event opens in your browser or that app for you to save.

**Reminders · optional.** Asked the first time you send a call's action items to Reminders. macOS has no add-only access for Reminders, so it asks for full access, but the app only adds reminders, to your default list, and never reads them. Things and OmniFocus need no permission: the tasks open in that app.

**Nothing else.** The app does not use Accessibility, Full Disk Access or Contacts, and never reads your calendar or reminders. Recordings are plain files in `~/Music/Digisensus Recorder`; the Mac App Store version is sandboxed and can reach that folder and nothing else of yours.

## FAQ

**How do I record calls on a Mac?**
Install Digisensus Recorder and allow the Microphone and System Audio Recording permissions (see Permissions above). With auto-record on, it records every call as it starts and stops when you hang up. You can also press Record in the menu bar at any time.

**Can it record FaceTime, WhatsApp and phone calls on a Mac?**
Yes. It records FaceTime, WhatsApp, Viber, Telegram, Zoom, Google Meet, Microsoft Teams, Slack and any other app that plays call audio on your Mac or MacBook. iPhone phone calls are recorded when you answer them on your Mac through Continuity.

**Is it a bot-free meeting recorder?**
Yes. No notetaker bot joins your Zoom, Meet or Teams call. The app records the audio on your Mac, so nobody sees an extra participant, and it also works for calls that aren't scheduled meetings.

**Is there an open source alternative to Granola, Otter.ai or Fireflies?**
Digisensus Recorder is free and open source under the GPL. Like them, it gives you transcripts and AI meeting notes. It also records any call, not just meetings, keeps the recordings on your Mac, and lets you use your own transcription server.

**Where are my recordings stored?**
On your Mac, as Ogg Opus audio files in `~/Music/Digisensus Recorder`. Nothing is uploaded unless you ask for a transcript or set up Submit Calls. Transcription runs on the Digisensus service or on an OpenAI-compatible server you choose, which can be one running on your own Mac.

**What does the app send to Digisensus when I don't use the Digisensus service?**
Every 15 minutes while it runs, the app checks for messages from Digisensus, sending its version and how it was installed (the download, Homebrew or the App Store). While you are not signed in, it also asks at launch whether the free calls are offered where you are, with the same two details. The App Store version asks once whether to share anonymous statistics, and sends them without any identifier only if you say yes. In the other versions, unless you turn off Settings › Advanced › Share usage statistics, the check also carries an identifier derived from your Mac (a one-way hash, not the serial number), whether the app just started, the Mac model and chip (such as Mac16,5 and Apple M4 Max), your preferred language, the language the app is shown in and which AI service you chose (Digisensus, your own or none, and for your own the kind, such as Ollama or OpenAI, never its address or key). That is how we count how many people use each version. Recordings, transcripts and notes are never part of it.

**I used the direct download. Can I switch to the Mac App Store version?**
Yes. On its first launch the App Store version copies your library (transcripts, summaries, titles, notes, tags) and settings from the direct download, and leaves the original untouched. Sign in again, or re-enter your own API keys, in Settings › Transcription & AI: macOS keeps passwords and keys private to the copy that saved them. Recordings are shared, since both use `~/Music/Digisensus Recorder`. You'll be asked for the permissions again, because macOS treats the App Store copy as a new app.

**Is it free?**
Yes. Recording is free with no account. Digisensus transcribes and summarises your first 3 calls with no sign-up; after that, sign in with your email and it stays free, up to 3 hours of transcripts a day. Or use your own AI service instead.

**Is it legal to record calls?**
Recording laws differ between countries and states. Telling others that the call is being recorded, and getting their consent where required, is up to you.

## Build from source

Requires a Mac with Apple silicon running macOS 15 Sequoia or later, and the Swift 6 toolchain (Xcode or the command-line tools).

```sh
swift build            # debug build
swift test             # unit tests
./build.sh             # builds "Digisensus Recorder.app" into ./build
```

With the Command Line Tools alone (no Xcode), `swift test` needs to be told where the Swift Testing macros are:

```sh
swift test --disable-xctest -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

The app is translated into 25 languages. Translations live in String Catalogs, `Resources/Localizable.xcstrings` and `Resources/InfoPlist.xcstrings` (the permission prompts). After changing text in the code, run `./localize.sh`: it builds once to collect every localizable string and syncs the catalog, so new strings show up untranslated and the localization test points at them. Compiling the catalogs into the app needs Xcode's `xcstringstool`; without Xcode, `build.sh` builds an English-only app.

`build.sh` signs with your first Developer ID identity (or `CODESIGN_ID`), falling back to ad-hoc signing, which makes macOS ask for the microphone and system audio permissions again after every build. libopus and libogg come prebuilt in `Vendor/lib`; see [Vendor/README.md](Vendor/README.md) for how they were built.

### Development hooks

Environment variables the app reads, for working on it without a real call or a real server:

| Variable | Effect |
| --- | --- |
| `DIGISENSUS_SERVER` | Use this Digisensus backend (e.g. `http://localhost:8085`) for accounts, transcription, messages and updates. |
| `DSREC_ONBOARDING` | Show the first-launch walkthrough again. |
| `DSREC_SNAPSHOT=<folder>` | Render the walkthrough, main window, Settings and menu bar panel to PNGs in that folder, then quit. |
| `DSREC_DEMO` | Report every permission as allowed, for screenshots from a test bundle. |
| `DSREC_DETECT_PROCESS=<name>` | Treat that process holding the microphone as a call, so auto-record can be tested without one. |
| `DSREC_TAP_PROCESSES=<a,b>` | Tap these processes for the "Phone & FaceTime calls" source instead of the call daemons. |
| `DSREC_MESSAGES_POLL=<seconds>` | Check for messages this often (at least 5) instead of every 15 minutes. |
| `DSREC_UPDATE_QUIET=<seconds>` | How long the app must be idle before a downloaded update installs itself (default 10 minutes). |

The app logs to `~/Library/Logs/Digisensus Recorder.log` (Settings › Advanced › Show Log).

## License

Digisensus Recorder is licensed under the [GNU General Public License version 3](LICENSE), with additional terms under section 7 set out in [NOTICE](NOTICE). In short: you may use, study, change and share it, and works based on it stay open source under the same terms. They must keep the attribution "Based on Digisensus Recorder by Digisensus.com", with a link to https://digisensus.com, in their legal notices (in this app, Settings › License). They must also not present themselves as the official app or use the Digisensus name and logos as their own branding.

It is built on these open source projects, whose licenses are in [Resources/Licenses](Resources/Licenses):

| Project | Used for | License |
| --- | --- | --- |
| [Opus](https://opus-codec.org) (libopus) | Audio compression | BSD 3-Clause |
| [libogg](https://xiph.org/ogg/) | Ogg file format | BSD 3-Clause |
| [GRDB.swift](https://github.com/groue/GRDB.swift) | Recording library, transcripts and search | MIT |
| [Sparkle](https://sparkle-project.org) | Updates (not in the App Store build) | MIT |
