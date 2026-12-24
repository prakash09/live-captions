# Live Captions for macOS

Show live English subtitles over browser videos, calls and other Mac audio.
Switch to the microphone to caption nearby speech. The app runs in the menu
bar and processes audio on your Mac. It keeps a short audio buffer in memory
and does not save audio or transcripts.

**Already installed?** Open Live Captions from your Applications folder.
Click the caption bubble in the menu bar and select **Mac audio · browsers and apps**
and **Auto-detect → English · Cohere**. Play a video with speech.

## Set up a Mac

Use an Apple silicon Mac. The app targets macOS 15 and later. The tested
build uses Swift 6.4 and the macOS 27 SDK. Use these tools or newer to build
the app. The SDK must include the Foundation Models framework.

### 1. Install the tools and clone the repo

Run these commands in Terminal. If you need Apple's Command Line Tools,
run `xcode-select --install` first and finish the installation. The commands
below use [Homebrew](https://brew.sh/) and a GitHub account with access
to this private repository.

```sh
swift --version
xcrun --show-sdk-version
brew install gh uv
gh auth status || gh auth login
gh repo clone prakash09/live-captions
cd live-captions
```

Keep this directory in a permanent location. The built app links to the
Python environment inside it, even if you copy the app to Applications.

### 2. Prepare the speech models

In Spokenly, download **Parakeet Ultra** and **Cohere Transcribe 2.0 Nano**
as local models. Live Captions reads the same Core ML files. You can quit
Spokenly after the downloads finish. The repository does not include model weights.

Check the two directories in Terminal.

```sh
models="$HOME/Library/Application Support/FluidAudio/Models"
ls "$models/parakeet-ultra"
ls "$models/cohere-transcribe/v2-nano-w8b"
```

| Model | Files to look for |
| --- | --- |
| Parakeet Ultra | `Encoder.mlmodelc`, `Decoder.mlmodelc`, `Preprocessor.mlmodelc`, `JointDecisionv3.mlmodelc`, `parakeet_v3_vocab.json` |
| Cohere Nano | `cohere_encoder.mlmodelc`, `cohere_decoder_cache_external_v2.mlmodelc`, `vocab.json` |

Parakeet is required at startup. If Cohere is missing, the app can still
use Parakeet for English and Whisper for translation. The Cohere tests
require the specific Spokenly export listed above.

### 3. Build, cache Whisper and launch

From the repository root, run the following commands with internet access.
The build script creates a Python 3.12 environment with uv, builds the Swift
app and signs it locally. The second command downloads the multilingual
Whisper Base model to your Hugging Face cache. Skip that command if this
model is already cached.

```sh
./build.sh
.venv/bin/python -c 'from faster_whisper.utils import download_model; print(download_model("base"))'
open "dist/Live Captions.app"
```

After setup, captioning works offline. No API key is required. On subsequent
launches, run only `open "dist/Live Captions.app"` from the repository root.

### 4. Allow audio capture

1. Allow system audio recording when macOS asks. The app captures audio only.
2. Look for the caption bubble in the menu bar. The app has no Dock window.
3. Play one video with clear speech. Check that English subtitles appear.
4. Select **Microphone · nearby speech** only if you want to caption the room.
   Allow microphone access when asked.

## Controls

| Menu option | Behaviour |
| --- | --- |
| Mac audio · browsers and apps | Capture all Mac playback together, including browser tabs. |
| Microphone · nearby speech | Use the default microphone instead of Mac playback. |
| Auto-detect → English · Cohere | Identify the language with Whisper. Use Cohere when supported and translate its text locally with Apple Intelligence. |
| English only · Parakeet | Skip language detection and transcribe English with Parakeet. |
| Larger subtitles / Show at top | Change the subtitle size or position. |
| Pause captions / Start captions | Stop or resume audio capture. |

The menu shows the speech model used for the last caption. Apple Intelligence
translation requires macOS 26 or later and an available on-device model.
Whisper translates the audio directly for Hindi, uncertain language detection
and cases where Cohere or local text translation is unavailable.

Automatic mode normally starts after 1.7 seconds of speech and requests
updates every 1.3 seconds. Processing adds some delay. The model receives
up to eight seconds of audio for context. A half-second pause ends a phrase.
Continuous speech carries 0.6 seconds of overlap into the next window.

The overlay shows up to 12 words or 78 characters. It clears after three
seconds without a new caption. Early words can change as more speech arrives.

## Troubleshooting

- **No browser subtitles** — Select Mac audio. Open **Audio permissions…**
  and check **System Settings → Privacy & Security → Screen & System Audio Recording**.
  Quit and reopen the app after changing permissions. A new local build can
  trigger another permission prompt.
- **Whisper unavailable** — Repeat the Whisper download in step 3 under the
  same macOS account. The app only reads cached models at runtime.
- **Wrong or mixed subtitles** — Pause other tabs and calls. Mac audio mixes
  all playback. Protected media may produce silence.
- **Changed audio device** — Pause and restart captions.
- **Moved the project** — Quit the app and run `./build.sh` in the new location.
  Launch the newly built copy from `dist`.

## Run the tests

Build the app and prepare all three speech models first. Run from the
repository root. The explicit plug-in path helps the Command Line Tools find
Swift Testing during incremental builds.

```sh
swift test -c release -Xswiftc -plugin-path -Xswiftc "$(dirname "$(xcrun --find swiftc)")/../lib/swift/host/plugins/testing"
```

The tests use English and Spanish recordings from the pinned FluidAudio
package. They cover model output, silence, audio conversion, speech windows
and the display limit. To check real audio permissions, play a browser video
and pause it. The last caption should clear after about three seconds.
