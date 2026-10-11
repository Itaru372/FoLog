# FoLog design exploration

Ten independent image concepts, generated with the built-in Image Gen tool. These are visual concepts, not implemented screens. Selection numbers follow the order in which images were displayed in chat.

## Sources inspected

- https://apps.apple.com/jp/app/instagram/id389801252
- https://apps.apple.com/jp/app/id1459645446
- https://apps.apple.com/jp/app/setlog/id6587576438
- Existing FoLog docs/screenshots/today.png and focus-room.png; TodayView.swift, FocusDesign.swift and FoLogApp.swift.

The external references are official public App Store promotional screenshots, not authenticated live in-app sessions. Agent Reach / Exa search was unavailable; web search and in-app browser inspection supplied the sources.

## Review notes

All depicted people and records are illustrative. AI images can contain incorrect microcopy, inconsistent mock numbers, or visual details not requested in the prompt. Before implementation, correct all privacy statements to: camera frames are classified on device, not stored, and discarded. No automatic sharing of camera frames. Do not infer focus quality from time logged. Replace generated extra coaching copy with short action-oriented Japanese. Review brand distinctiveness at small icon size, especially simple lowercase f logos. Simplify repeated charts and rings in the chosen design.

## Shared generation prompt

Create realistic, production-quality UI designs with clear hierarchy, strong typography, intentional imagery, and purposeful spacing. This is ONE independent complete redesign direction for FoLog, an existing native Japanese iOS study/work focus log app for high-school and university-age people familiar with Instagram, BeReal and setlog. Completely reimagine app icon, visual identity, language and UI; existing lilac mascot design is being replaced.
REFERENCE ROLES: first 3 attached images are CURRENT public official App Store captures of setlog, BeReal, Instagram, inspiration only, not cloning their logos. Last 2 are existing FoLog app captures for FUNCTIONAL CONTEXT ONLY, NOT a visual style to retain. Reference product code: /Users/okazaki_itaru/Documents/ChatGPT/FoLog/FoLog/Views/TodayView.swift and FoLog/Design/FocusDesign.swift: start session, choose duration (default25 minutes), optionally on-device camera activity classification, timer elapsed, pause, break, finish, today's active minutes, private friends' optional statuses. No AI focus score. No ranking. No public photos, camera archives, automatic desk photo sharing. Any photo used is an explicitly user-chosen profile/avatar/cover for design, not AI frames.
OUTPUT: one 1440x1024 landscape design presentation of ONE coherent concept: left narrow identity column with unique original app icon displayed at 144x144 and 48x48 plus wordmark 'FoLog' and the descriptive concept title; middle flat HOME app content 390x844 logical pixels; right flat ACTIVE FOCUS app content 390x844 logical pixels. These are 2 screens of SAME single concept, not multiple options. Show app content only, NO device bezel, phone body, notch, Dynamic Island, OS status bar, clock/battery, home indicator, browser chrome, device shadow or rounded device mask. Screens start below small descriptive labels 'ホーム' and '集中中'. Do not center UI within nested app cards; use flat product surfaces and natural negative space.
Homepage main purpose: easy start and useful personal log, one clear primary action 'はじめる' or '勉強をはじめる'. No feature inventory. Supporting today total '今日 45分', optional private friend status '2人が勉強中' with a few avatars, recent records '英語 25分', '数学 20分'. Visible app navigation can be 'ホーム', 'ログ', '友だち'; settings/予定 reachable quietly. Show only 1-2 supporting areas. Focus screen '英語', large elapsed timer '12:48', '目標 25分', short '記録中' label, controls '一時停止', '休憩', '終了'. Camera is not shown by default; small private camera viewfinder action, no camera-first photo-sharing premise. Optional unobtrusive 'アプリを開いたまま使ってね'. Use short natural Japanese, no forced slang, no pep-talk paragraphs, no emojis as UI icons. Original crisp professional icon design distinct from reference brands, not a generic mascot.
Use spacing/grouping/alignment/typography first, separators second, surface tint third, borders sparingly, shadows last. No cards inside cards. Body14-16 logical px, max2 font families, iOS-like SF Pro and good Japanese sans. Readable contrast and touch targets, no clutter, no gradients as default. Vary structure, hierarchy and brand, not palette alone.
DATA FRESHNESS: current date is 2026-10-08 Japan, Thursday, show '10月8日(木)' if date needed. Containing week Oct5(Mon) to Oct11(Sun); don't use old dates from source capture. All UI data is illustrative mock data. Polished, plausible, buildable native consumer app, not marketing dashboard.

