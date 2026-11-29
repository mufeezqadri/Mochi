# Mochi Open-Source Launch Checklist

Use this checklist to verify every technical, legal, GitHub, and marketing step before announcing Mochi publicly.

## 1. Repository & Legal Readiness
- [ ] Licence selected and `LICENSE` file committed at repository root (update `README.md` licence badge/section to match).
- [ ] `THIRD-PARTY-NOTICES.md` verified (`Glance for Mac` MIT, `Sparkle` BSD-3-Clause-style, `mediaremote-adapter` BSD-3-Clause).
- [ ] `Vendor/mediaremote-adapter/LICENSE` and `VERSION` intact.
- [ ] Secret scan completed: no API keys, Keychain exports, developer signing certs, personal screenshots, or `.superpowers/` artifacts tracked in Git.
- [ ] Uncommitted feature work reviewed and committed cleanly to `main` (and local branch synced with `origin/main`).

## 2. Build, Tests & Release Artifacts
- [ ] `make test` (`swift test --no-parallel` and `swift test`) passes cleanly.
- [ ] `make build` succeeds and `codesign --verify --deep --strict build/Mochi.app` passes.
- [ ] Version confirmed in `Resources/Info.plist` (`make version V=0.1.0` or target launch version).
- [ ] Universal DMG built (`make dmg` → `build/Mochi-<version>.dmg`) and tested on a clean macOS account (including Gatekeeper "Open Anyway" flow if ad-hoc signed, or notarization if Developer ID signed).
- [ ] `make appcast NOTES=notes.md` generated if distributing via Sparkle auto-updates, and `SUFeedURL` verified against `https://github.com/mufeezqadri/Mochi/releases/latest/download/appcast.xml`.
- [ ] Git tag (`v0.1.0`) and GitHub Release created (`make publish` or `gh release create`) with SHA-256 checksum in release notes.

## 3. GitHub Repository & Community Setup
- [ ] Repository description updated: *"Mochi — A community-driven macOS productivity app that turns your notch into a beautiful, customizable workspace."*
- [ ] Topics added: `macos`, `swift`, `swiftui`, `macbook`, `notch`, `dynamic-island`, `productivity`, `open-source`, `desktop-app`, `widgets`, `screen-recorder`, `clipboard-manager`, `ai-assistant`.
- [ ] GitHub Discussions enabled (General, Ideas, Show and tell, Q&A).
- [ ] GitHub Private Vulnerability Reporting and Dependabot alerts enabled under **Settings → Code security and analysis**.
- [ ] Labels synced from `.github/labels.yml`.
- [ ] Initial `good first issue` and `help wanted` issues published so new contributors have clear entry points.
- [ ] CI workflow enabled and passing on `main`.

## 4. Visuals & Demo Assets
- [ ] 30–45 second demo video recorded following `launch/demo-video-script.md` (clean desktop wallpaper, Do Not Disturb on, no personal notifications or files visible).
- [ ] Demo GIF / MP4 uploaded and linked in `README.md` (replacing the demo placeholder).
- [ ] Clean live notch screenshots captured and checked for PII before adding to `docs/assets/` or release notes.

## 5. Public Launch Day
- [ ] Verify all links (`https://github.com/mufeezqadri/Mochi`, `https://github.com/mufeezqadri/Mochi/releases/tag/v0.1.0`, `CONTRIBUTING.md`) resolve with HTTP 200.
- [ ] Publish GitHub Release first so download links work immediately.
- [ ] Post **Show HN** (`launch/hacker-news-show-hn.md`) and monitor comments for the first 3–4 hours.
- [ ] Post on **Reddit** (`launch/reddit-announcement.md` — `r/macapps`, `r/Swift`, `r/macOS`).
- [ ] Post on **LinkedIn** (`launch/linkedin-announcement.md`) and **X / Mastodon / Bluesky** (`launch/social-media-copy.md`).
- [ ] Launch on **Product Hunt** (`launch/product-hunt-description.md`) once demo video and screenshots are finalized.
- [ ] Triage incoming bug reports, label issues, and welcome early contributors promptly.
