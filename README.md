# FoLog

English | [日本語](./README.ja.md)

![FoLog overview](./en-folog-readme-hero.png)

When I'm studying at my desk, I end up scrolling short videos on my phone and getting sucked in way too often. So I put FoLog on my iPhone, point the camera at myself, and record the session. It scores how focused I was and turns the session into a 10-second video to share with friends.

**Website:** [folog.vercel.app](https://folog.vercel.app/)

It's not on the App Store yet because of budget, though I plan to submit it soon.

## Why I built this

- I kept messing around on TikTok and Instagram while studying.<br>I'd actually focus if someone were watching me...<br>So I got the idea for **an app that lets my phone keep an eye on me**.<br>Still, if my phone is right there, I'm going to touch it anyway.<br>So I made it **send a notification when I open another app and start slacking off**.
- Sharing stuff with friends is popular right now, so I added that too (like BeReal).
- Videos of me studying are pretty private, so I kept the AI checks local on the device.

## What it does
- **10-second study videos**: packs one focus session into a 10-second time-lapse.
- **Focus score**: AI checks your session on the phone and scores how focused you were.
- **Private friend sharing**: you pick what to share, and the 10-second videos are encrypted when sent to friends.

## Screenshots

<p align="center">
  <img src="./en-01-today.png" alt="Home" width="23%">
  <img src="./en-02-focusing.png" alt="Focusing" width="23%">
  <img src="./en-03-reflection.png" alt="Reflection" width="23%">
  <img src="./en-04-focus-score.png" alt="Focus Score" width="23%">
</p>

<p align="center">
  <img src="./en-05-timelapse.png" alt="Time-lapse" width="23%">
  <img src="./en-06-records.png" alt="Logs" width="23%">
  <img src="./en-07-friends.png" alt="Friends" width="23%">
  <img src="./en-08-video-sharing.png" alt="Video Sharing" width="23%">
</p>

## How it works / things I had to figure out

- I used **iOS ScreenCaptureKit** so the app can notify you right away when you open TikTok, Instagram, or anything unrelated to studying, and paired it with **background CPU AI inference** to judge what's on screen.
- Devices with under 4.5 GB of RAM can't fit the 2B model, so it **automatically switches between LFM3-VL-2B and LFM2.5-VL-450M depending on RAM**.
- Checking what you're doing on your phone during a session has to run in the background, and **iOS doesn't allow GPU usage in the background**. Whenever a background check is needed, it **switches to CPU inference automatically**.
- **Screen frames get deleted automatically right after the on-device AI finishes processing them.** Shared videos are encrypted too.

## Tech stack

- **iOS app / widgets**: Swift, SwiftUI (iOS 26.0+), WidgetKit / ActivityKit (Live Activities, Dynamic Island), SwiftData, AVFoundation, App Intents, ScreenCaptureKit (iOS 27+ device)<br>*Because of these APIs, the app requires iOS 26 or later, and the full feature set needs iOS 27+.*
- **On-device AI**:
  - `llama.cpp` (Objective-C++ bridge) + LiquidAI `LFM3-VL-2B` (GGUF Q4_0, devices with 4.5 GB RAM or more)
  - `mlx-swift` / `mlx-swift-lm` / `swift-transformers` + LiquidAI `LFM2.5-VL-450M` (4-bit, devices with under 4.5 GB RAM)<br>*I might switch this to a fine-tuned model of my own later.*
- **Backend / auth / web**: Supabase (PostgreSQL, RLS, Edge Functions), static HTML/CSS/JS (served on Vercel for auth screens and the landing page) (might add PostHog later for A/B tests, both in the app and on the website).
- **Dev tools**: XcodeGen, custom scripts (`scripts/dev.sh`, `scripts/check.sh`)

## How to run it

### Requirements
- macOS / Xcode 27 or later (iOS 26.0+ SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- `cmake`, `ninja` (needed to build the `llama.cpp` runtime)
- Node.js (optional, only if you want to run the web tests)

### Steps

1. Clone this repo
   ```sh
   git clone https://github.com/Itaru372/FoLog.git
   cd FoLog
   ```

2. Build `Native/LFMRuntime.xcframework` from the tested `llama.cpp` revision
   (It's excluded from Git because of its file size.)
   ```sh
   git clone https://github.com/ggml-org/llama.cpp.git ../llama.cpp
   git -C ../llama.cpp checkout 8642541b255bfb5dc39cd351a178be09013a55d6
   LFM_LLAMA_SOURCE=../llama.cpp ./scripts/build_runtime.sh
   ```

3. Build for the Simulator and run the unit tests
   ```sh
   ./scripts/dev.sh build
   ./scripts/dev.sh test
   ```
   If your Simulator has a different name, pass it like `FOLOG_SIM="iPhone 17 Pro" ./scripts/dev.sh build`.

4. Preview screens with demo data presets
   ```sh
   ./scripts/dev.sh launch home
   ```
   Other presets include `focus` / `reflection` / `friends` / `records` / `schedules` / `onboarding` (run `./scripts/dev.sh launch --list` for the full list).

5. Running on a real device
   - Camera recording, generating the 10-second time-lapse, and running on-device AI inference **don't work in the Simulator, so you'll need a real iPhone**.
   - Before building for a device, change `DEVELOPMENT_TEAM` in `project.yml` to your own Apple Developer Team and run `xcodegen generate` (if you just want an unsigned build check, run `./scripts/dev.sh device-build`).
   - The AI model can optionally be downloaded directly from Hugging Face inside the app on first launch.

6. (Optional) Run lint and web tests (for passkey login and related auth flows)
   ```sh
   ./scripts/check.sh
   npm --prefix web test
   ```

## About AI usage
- **Development**: Most of the code was written by AI.<br>I only really specialize in Swift, so I rely on **AI code reviews and agent harness setups** to keep the code in good shape.<br>I use **Codex, Antigravity, and Devin**.
- **In the app**: AI handles the focus score using **LiquidAI's LFM models**, which you can optionally download onto your phone.
- **This README**: Japanese is my native language, so I **typed the whole Japanese version myself** and only used **Gemini 4 Neon** to translate it into English.
