# CueCard

**English** | [한국어](README.ko.md)

A teleprompter card for macOS that only you can see. It floats at the top centre of your screen, just below the camera, and shows what to say and what to do, one cue at a time. It stays out of screen recordings made on the same Mac (checked with OBS) and never makes a sound.

- Standalone Mac app. It is not an OBS plugin, and OBS does not need any setup.
- Scripts are plain text files (`.txt`, `.md`).
- Global hotkeys work while you use other apps.
- It can listen to you read and move on by itself. Speech is recognised on your Mac; nothing is saved or sent.
- The app asks for no macOS permissions, except the microphone if you turn on `Voice`.

The interface comes in English, Korean, Japanese and Simplified Chinese. It follows your macOS language, and you can change it in `Settings` > `Language`. The language switches at once, without a restart.

## Build

Requires macOS 26 or later and Xcode (built and tested with Swift 6.4 on macOS 27.3).

```
git clone https://github.com/jabiuscom/cuecard.git
cd cuecard
./build.sh
```

This creates `build/CueCard.app` and `build/cuecard-verify`, the capture checker. The script runs a lint for code that could open a recordable window or play a sound, then the tests, the release build and the app bundling.

- Skip the tests: `SKIP_TESTS=1 ./build.sh`
- Lint only: `./build.sh lint`

After rebuilding, quit CueCard and open it again.

## Start

1. Open `build/CueCard.app`. The card appears at the top centre of the main display. There is no Dock icon or menu bar item.
2. The first launch creates `~/Movies/CueCard` and opens a sample script that teaches the keys.
3. To use your own script, press `Scripts`, then `Open folder`. Duplicate the sample, edit it, and pick it from the list. You can also drop a file on the card.

The card re-reads the file each time you save and keeps your place. In TextEdit, choose Format > Make Plain Text before saving as `.txt`.

| Button | Meaning |
|---|---|
| `Scripts` | Open or edit a script, show the folder |
| `Sections` | Jump to a section |
| `◀ Prev` / `Next ▶` | Previous / next cue |
| `Start` | Back to the start |
| `Auto` | Auto-advance at a set speed |
| `Voice` | Listen and move on when you finish reading |
| `A−` / `A+` | Smaller / larger text |
| `Settings` | Text size, opacity, speed, upcoming cues, language |
| `Check` | Check that the card is hidden from recording |
| `Lock` | Clicks pass through the card |
| `Hide` | Hide the card from your own screen |
| `Quit` | Quit |

If you lose the card or it is locked, open the app again. The card comes back unlocked.

## Writing a script

One rule to remember: **a blank line starts the next cue.**

```text
@title: Product demo
@target: 3 min

# Opening
[Scene] Face, large
(smiling) Hello. / Today I will show you *one new thing*.

[Screen] Open the settings window
This is the button to press.

[Pause 2s]

# Closing
That is all for today.
```

| Write | Result |
|---|---|
| Plain text | Words to say |
| Blank line | Next cue |
| `# Opening` | Section title, a jump target |
| `[Screen] Open settings` | Direction. The tag can be any text |
| `[Pause 2s]` | Pause for 2 seconds |
| `(smiling) Hello.` | Acting note, then words to say |
| `*half*` | Emphasis |
| `one / two` | Breath mark, with a space on each side |
| `// note` | Comment, never shown |
| `@title: …` | Script title |
| `@speed: 290` | Auto-advance speed, 180 to 400. In English, 280 is about 150 words a minute |
| `@target: 3 min` | Target time. The clock turns orange when you pass it |
| `\[like this]` | A leading `\` keeps the line as words to say |

Keep cues short: the card warns you when the words in one cue pass 180 characters (90 in Korean, Japanese and Chinese). You can write the `@` names and the tags in any of the four languages, whatever language the interface is in:

| | English | Korean | Japanese | Chinese |
|---|---|---|---|---|
| Title | `@title` | `@제목` | `@タイトル` | `@标题` |
| Speed | `@speed` | `@속도` | `@速度` | `@速度` |
| Target time | `@target: 3 min` | `@목표: 3분` | `@目標: 3分` | `@目标: 3分钟` |
| Pause | `[Pause 2s]` | `[쉼 2초]` | `[間 2秒]` | `[停顿 2秒]` |

Directions are reminders only. They do not switch OBS scenes.

## Hotkeys

⌃⌥⌘ means Control, Option and Command together. Both columns are always active.

| Action | Keyboard | For button decks |
|---|---|---|
| Next | ⌃⌥⌘↓ | ⌃⌥⌘] |
| Previous | ⌃⌥⌘↑ | ⌃⌥⌘[ |
| Next section | ⌃⌥⌘→ | ⌃⌥⌘= |
| Previous section | ⌃⌥⌘← | ⌃⌥⌘- |
| Auto-advance on/off | ⌃⌥⌘Space | ⌃⌥⌘P |
| Voice-advance on/off | ⌃⌥⌘V | same |
| Hide/show the card | ⌃⌥⌘H | same |
| Back to the start | ⌃⌥⌘0 | same |
| Lock/unlock | ⌃⌥⌘C | same |

Auto-advance follows the length of the words. On a cue with a direction it waits for you, and the card shows `Auto · press Next to go on` in orange.

You can also send commands from a terminal:

```
build/CueCard.app/Contents/MacOS/CueCard --send next
```

Commands: `next`, `prev`, `next-section`, `prev-section`, `restart`, `auto`, `voice`, `hide`, `show`, `lock`, `bigger`, `smaller`, `reload`, `quit`.

## Voice-advance

Press `Voice` and read. The card moves on when you finish a cue, usually within a second.

- You do not have to be word-perfect. Asides, small mistakes and starting a sentence over are fine.
- If you change the ending, just start the next cue. The card catches up after its first few words.
- A cue with a direction stays until you start reading the next one, so you can finish the action first. The card shows `Voice · say the next cue to go on`.
- `[Pause 2s]` is waited out. The hotkeys and buttons still work at any time.
- It uses the default input device in System Settings and shares it with OBS.

**Press it once before you record.** The first time, macOS asks for the microphone, and that dialog can appear in a recording. The first use of a language may also download a speech file from Apple. If you rebuild the app, macOS may ask again.

## Check before you record

1. Open OBS so its preview shows the display the card is on.
2. Press `Check`. The card turns pink and a green strip appears next to it. The strip is recordable on purpose.
3. Look at the OBS preview and press the matching button:

| You see | Press |
|---|---|
| Only the green strip | `Only green (pass)`: passed |
| The pink card too | `Pink too`: failed. Move the card to a display you are not recording |
| Neither | `No green either`: OBS is not capturing this display, so nothing was checked |

`점검.command` measures the same thing by capturing the screen. It needs CueCard running and unlocked, and the terminal needs the Screen & System Audio Recording permission. Its output is in Korean only.

| Badge | Meaning |
|---|---|
| Green `Hidden from recording` | Hidden, and checked with this version of macOS, OBS and CueCard |
| Orange `Check needed` | Hiding is on but has not been checked with these versions |
| Orange `Could not read the hidden state` | The state could not be read. Restart CueCard and check again |
| Red `Check failed · visible in recording` | The last check showed the card in the recording |
| Red `May show in recording` | A window may be recordable. The script text is blanked automatically |

## Limits

- Only screen capture on the same Mac is covered. A camera pointed at the display, an HDMI capture card and screen mirroring (AirPlay, Sidecar) all show the card.
- Only OBS has been checked. Run the check in any other recording or meeting app before relying on it.
- The mouse pointer is still recorded. Lock the card while recording.
- If the script is open in an editor, that editor window is recorded.
- Check again after updating macOS or OBS.
- There is no continuous scrolling.
- Voice-advance follows one language per script. Loud music or other voices can delay it or mislead it.

## What has been tested

As of 2026-12-28, with macOS 27.3 (26C62), OBS 33.0.3 and CueCard 1.2.0.

Tested:

- In the real OBS preview of a full-display capture, the green strip was visible and the card directly above it was not (on 1.0.1; the hiding code is unchanged since).
- 223 automated tests pass. They include a check that no interface text is missing a translation.
- Every language: the main card, settings, script list and check screen, and switching while the app is open.
- Hotkeys, `--send`, reload on save, lock and second launch (on 1.0.0; that code is nearly unchanged since).
- Recording of check results, the long-cue warning on save, hiding and showing the card.

Not tested:

- Voice-advance with a real microphone and a person speaking, together with OBS, or in any language but Korean. It was tested with synthesized Korean speech played into the app, including background noise, a restarted sentence and a changed ending.
- The Japanese and Chinese texts have not been reviewed by native speakers.
- A finished recording file; only the preview was looked at. Make a 10-second test recording first.
- Mouse actions: moving and resizing the card, dropping a file, the file picker.
- Physical button decks, plugging displays in or out, and apps other than OBS.

## Adding a language

1. Add a case to `Lang` and a column to the table in `Sources/CueCore/L10n.swift`. The Korean text is the key.
2. Add a sample script to `Examples`, its file name to `ScriptLibrary.swift`, and a copy line to `build.sh`.
3. Add the language to `CFBundleLocalizations` in `Packaging/Info.plist`.
4. Add the language and its sample to `Tests/CueCoreTests/L10nTests.swift`, then run `./build.sh`. The tests report missing translations.

## License

[MIT](LICENSE)
