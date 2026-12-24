# Live Captions for macOS

Open `dist/Live Captions.app`. Allow system audio recording when macOS asks.
Play a video in a browser or another app. Subtitles appear above the bottom
of the screen. The overlay shows up to 12 recent words or 78 characters,
whichever fits first. It clears after three seconds without a new line.
The model still receives up to eight seconds of audio for context.
A half-second pause ends the phrase. Continuous speech carries 0.6 seconds
of overlap into the next window.

Click the caption bubble in the menu bar to pause, quit, move the subtitles
to the top or increase the type size. The panel lets clicks pass through.

- **Mac audio** captures all playback together, including browser tabs and calls.
  Pause other audio if speech overlaps. Protected playback can be silent.
- **Microphone** uses the default input for nearby speech. It requires microphone
  access. You can use one source at a time.
- **Auto-detect → English · Cohere** loads Parakeet Ultra and Cohere
  Transcribe 2.0 Nano at startup. Whisper Base identifies the language.
  Cohere transcribes supported speech. For other languages, uncertain
  detection or unavailable translation, Whisper translates the audio.
  Parakeet handles English if Cohere cannot return a transcript.
- **English only · Parakeet** skips detection and uses Parakeet directly.

The menu shows the speech model that produced the last caption.
For supported non-English speech, the app translates Cohere text with
Apple's on-device language model. This requires macOS 26 or later and
Apple Intelligence. Hindi uses Whisper directly. Short phrases and mixed
languages can give inaccurate results. Words can change as speech continues.

If subtitles do not appear, open **Audio permissions…** from the app menu.
Allow Live Captions under System Settings → Privacy & Security → Screen &
System Audio Recording. Quit and reopen the app after changing permissions.
If you change output devices, pause and restart captions.

## Local setup

This build uses the existing model files and a local Python environment.
Keep the project directory and the model caches in place.

- Swift 6.2 or later, macOS 15 or later on Apple silicon, and uv.
- Spokenly's Core ML files in
  `~/Library/Application Support/FluidAudio/Models/parakeet-ultra` and
  `~/Library/Application Support/FluidAudio/Models/cohere-transcribe/v2-nano-w8b`.
- The local Hugging Face snapshot of `Systran/faster-whisper-base`.

Run `./build.sh` to install the dependencies and build the app.
Run the tests after the build. Pass the plug-in path explicitly because the
Command Line Tools can miss TestingMacros on incremental builds.

```sh
swift test -c release -Xswiftc -plugin-path -Xswiftc "$(dirname "$(xcrun --find swiftc)")/../lib/swift/host/plugins/testing"
```

The tests use real English and Spanish speech fixtures from the pinned FluidAudio package.
Run `open "dist/Live Captions.app"` to launch.

The app uses a Core Audio tap for playback. It does not capture video.
It keeps a short rolling buffer in memory and does not save recordings
or transcripts. The translator runs as a local process with Hugging Face
offline mode enabled. No API key or cloud translation service is required.
