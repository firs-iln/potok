<p align="center">
  <img src="Logo.png" width="112" height="112" alt="Potok logo">
</p>
<h1 align="center">Potok · Поток</h1>
<p align="center"><a href="README.md">Русский</a> · <b>English</b></p>

Save a video with sound or keep just the original audio stream. Potok shows the quality, size and bitrate before you download. Turn on **UVR** to get three files in one folder — the original, vocals and instrumental.

**[Download for Mac · DMG](https://github.com/firs-iln/potok/releases/download/v1.6/Potok-1.6-macOS-arm64.dmg)** · [Download ZIP](https://github.com/firs-iln/potok/releases/download/v1.6/Potok-1.6-macOS-arm64.zip) · [Latest release](https://github.com/firs-iln/potok/releases/latest) · [Setup by agents](#setup-by-agents)

Requires Apple Silicon (M1 or later) and macOS 14 or later. The app interface is in Russian.

![Light and dark Player layout previews](Preview.png)

## Install

Open the DMG and drag **Поток.app** into **Applications**. Launch the app from there. If you downloaded the ZIP, extract it first.

> [!IMPORTANT]
> Version 1.6 uses an ad hoc signature and has not been notarized by Apple. macOS may block the first launch. Check the source of the download and read [Apple’s guidance](https://support.apple.com/en-us/102445).

## Updates

**Upgrading from 1.4 takes one manual install.** Quit the old app and replace it in Applications with the copy from the new DMG. Your preferences and installed model will carry over.

Starting with 1.5, Potok checks the [latest stable release](https://github.com/firs-iln/potok/releases/latest) about every six hours while running. When an update is available, you can review the changes, install it, ask for a reminder or skip that version. Potok delays a restart until your download or audio separation finishes.

- Choose **Поток → Проверить обновления…** to check now.
- Toggle **Проверять обновления автоматически** to turn background checks on or off.
- [Sparkle](https://sparkle-project.org/documentation/) verifies the signed update feed and the ZIP before extraction. Apple’s first-launch checks are separate. Checking for updates requires no GitHub account or browser access.

## Setup by agents

Copy this request into a coding assistant with access to your Mac.

```text
Install Potok from the latest stable release at https://github.com/firs-iln/potok/releases/latest.
Check for Apple Silicon and macOS 14 or later.
Download Potok-<version>-macOS-arm64.dmg and SHA256SUMS from the same release.
Compare the DMG SHA-256 with its exact filename in SHA256SUMS. Stop on mismatch.
Mount the image read-only and check the app with codesign --verify --deep --strict.
Copy Поток.app into Applications without interrupting active downloads. Eject the image.
If it is already installed, check its version first and avoid duplicate copies.
Leave macOS security settings intact. If Gatekeeper blocks launch, show me the warning.
Leave browser sign-in and cookie access to me.
Check the installed version and component status. Report what you installed and verified.
```

For development, ask your agent to clone the [repository](https://github.com/firs-iln/potok), follow [Build from source](#build-from-source) and report any skipped tests. Local builds require no update signing key.

## First launch

The app includes Python 3.12, yt-dlp, [EJS](https://github.com/yt-dlp/yt-dlp/wiki/EJS), Deno, FFmpeg, ffprobe, NumPy and ONNX Runtime. There is no need to install Homebrew, a compiler or Ultimate Vocal Remover on the receiving Mac.

Potok checks its own model folder and then the standard UVR installation under Applications. If the Inst HQ 3 model is missing, Potok downloads about 66.8 MB from the [UVR model repository](https://github.com/TRvlvr/model_repo/releases/tag/all_public_uvr_models) over HTTPS. It verifies the size and SHA-256 before placing the file in `~/Library/Application Support/Поток/Models/`. Audio processing runs locally.

Check versions and progress in **Поток → Компоненты…** (⌘,). If GitHub is unreachable, turn off UVR to save the original. Click **Проверить заново** to retry the model download. Reinstall from the full distribution if the bundled tools are damaged. The bundled yt-dlp updates with the app.

## How to use

Use Potok for your own recordings or material you have permission to save.

1. Paste one HTTP or HTTPS link. Plain URLs and Markdown links work. Choose a destination at the bottom of the window. The default is Downloads.
2. Select **Видео** (video with sound) or **Аудио** (audio only). Enable **UVR** for three tracks. You can change this on the confirmation screen.
3. Review the format, size, codec and bitrate. **Все форматы** lists the available streams. Choose **Скачать** (download) or **Скачать и разделить** (download and separate).
4. Paste another link as soon as you confirm. When both download slots are busy, choose **В очередь** (queue). Click a row for details or the folder icon to reveal saved files in Finder.

## Queue

- Potok runs **up to two downloads at once**. Remaining jobs start in order. Each keeps its own destination, mode, UVR setting and browser permission. A waiting job checks the link again when it starts. If the recording or selected format has changed, paste the link again to review the new selection.
- UVR processes **one track at a time** in the order originals become available. Downloads continue during separation. Inference uses up to half of the available CPU cores, capped at four threads. The cap drops to two on Macs with 8 GB of memory or less, in Low Power Mode or when the Mac is running hot at the start of separation. Potok checks the original and disk space again before processing.
- The × cancels one job. You can open the original while separation runs. If UVR fails or you stop it, click the row and choose **Повторить UVR** (retry UVR) to reuse the saved file. Leave the file in place until processing finishes.
- The queue lives in memory until you quit. Potok asks before quitting with active jobs and defers update restarts until the queue is idle. **Убрать завершённые** clears finished rows and keeps all saved files.

## Browser sign-in

Start without signing in. If the site requests authentication, Potok offers installed browsers supported by yt-dlp. Open this panel yourself with **Вход через браузер**. Dia is currently unsupported.

- If you’re signed in, choose the browser and authorize access. When you select a browser on the main screen, choose video or audio next.
- To sign in, click **Открыть сайт**. Log in on the website, return to Potok and confirm. The app waits for you without polling the browser. When a site prompted you, Potok remembers the selected mode and returns to the download review.
- If the prompt repeats, check that the recording is accessible in the selected browser and profile. With multiple profiles, yt-dlp may use the most recently active one. You can switch browsers or cancel.

Browser access requires HTTPS and your consent. [yt-dlp’s browser integration](https://github.com/yt-dlp/yt-dlp/wiki/FAQ#how-do-i-pass-cookies-to-yt-dlp) may read cookies for the entire profile. macOS may ask for Keychain access. Enter site passwords in the browser. Potok keeps no link history or persistent cookie export. Permission covers one link and its confirmed download. A queued download may read the selected browser profile again when it starts. Editing the link or cancelling clears access. Only the browser name is remembered as a suggestion.

## Appearance

The **Оформление** menu changes layouts independently of the light or dark theme.

- **⌘1 · Студия** — two illustrated panels with the UVR switch on the lower right.
- **⌘2 · Плеер** — the default frosted panel with the UVR switch below the two actions.
- **⌘3 · Плагин** — round controls with the UVR switch between them.

The initial theme follows macOS. Click the sun or moon to change it. The progress ring respects Reduce Motion and the panel respects Reduce Transparency.

## Vocal separation

UVR creates a folder named after the recording. Repeat downloads get a numbered folder.

- **01 Оригинал** preserves the original audio codec and file extension.
- **02 Вокал.wav** contains the decoded mix minus the instrumental.
- **03 Инструментал.wav** contains the instrumental estimated by the Inst HQ 3 model.

Both WAVs are aligned stereo tracks at 44.1 kHz, 32-bit float. At unity gain, their sum reproduces the decoded stereo mix at 44.1 kHz. Individual tracks can contain artifacts or leakage. Allow around 42.34 MB per minute for the two outputs and another 21.17 MB per minute for temporary processing.

The original is saved before separation starts and survives cancellation. Turn off UVR to keep only the original. Potok remembers your choice for audio downloads. Video downloads are unaffected.

## Quality and size

yt-dlp ranks streams by quality, codec and language. Potok selects `bv*+ba/b` for video and `ba/b` for audio. When no separate audio stream exists, the app warns you before downloading video and copying the audio stream with FFmpeg. It preserves the codec and avoids forcing a fixed bitrate. If the combined stream has an unknown audio codec, Potok tries an MKA container.

Sizes marked ≈ are estimates in decimal units. Container overhead can change the final size. **Нет данных** means there is no reliable estimate. Potok reports audio and container bitrates separately, inspects the final streams with ffprobe and checks the actual file size on disk.

The selected streams stay in memory until confirmation. Inspect the link again if the temporary media URL expires. Full playlists, live streams and DRM-protected media are unsupported.

## Build from source

Use an Apple Silicon Mac with macOS 14+, Command Line Tools with Swift 6, the system command-line Python and access to GitHub, PyPI and ffmpeg.org for the first build. Run these commands from the project root.

```bash
./build.sh
./test.sh
./package.sh --dmg
(cd dist && shasum -a 256 -c SHA256SUMS)
```

- `build.sh` creates `Поток.app` and keeps the previous copy in `.build/bundle.*/previous-bundle`. Quit the running app before replacing it. Use `--stage` for a test build under `.build/ship/`.
- `Packaging/runtime.py` checks the Python and FFmpeg hashes, installs pinned wheels from `Packaging/requirements.lock` and builds FFmpeg. `Packaging/sparkle.sh` verifies the Sparkle archive hash. Build inputs are cached in `.build/vendor`.
- Developer tests need a separate ffmpeg in PATH with lavfi, libx264 and libopus to generate synthetic media. Swift tests use simulated responses and the integration tests use a loopback server. Worker processes use the bundled tools. The real separation test is skipped if the model is missing. Tests use no personal browser sessions.
- `package.sh` creates app and source ZIPs from an explicit file list. Add `--dmg` for a disk image with an Applications shortcut. Checksums are written to `dist/SHA256SUMS`. Personal files, model weights, user settings and build caches stay out of distribution archives.
- See [third-party notices](Packaging/THIRD_PARTY.md) for included components, license locations and FFmpeg build instructions.

## Publish an update

Maintainers should increase both `CFBundleShortVersionString` and the numeric `CFBundleVersion` in `Sources/Info.plist`. Update `Packaging/Changes.html` and both README download links, then build and test.

```bash
./package.sh --dmg --updates
./release.sh
```

The first command signs the update archive and creates a signed `appcast.xml` with embedded release notes. This requires the maintainer’s Sparkle key for `local.aiproduce.potok` in macOS Keychain. The second command validates the signatures and files locally. Only the public key belongs in this repository. Keep a secure backup of the private key outside the project. Losing it may require a manual upgrade for existing users.

After pushing the commit and matching `v<version>` tag, run `./release.sh --publish` to publish via GitHub CLI. The script checks the remote tag against the current commit. The latest stable release must include the signed `appcast.xml` and the exact ZIP it references. Forks distributing their own builds should replace the repository URLs and public key before the first build.
