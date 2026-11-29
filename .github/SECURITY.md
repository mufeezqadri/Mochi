# Security Policy

## Reporting a Vulnerability

If you discover a security or privacy vulnerability in Mochi, **please do not open a public GitHub issue.**

Instead, please report it privately using **GitHub Private Vulnerability Reporting**:

1. Go to the **Security** tab of `mufeezqadri/Mochi` on GitHub.
2. Click **Report a vulnerability** (`https://github.com/mufeezqadri/Mochi/security/advisories/new`).
3. Include a clear description, reproduction steps, affected version or commit, and any relevant details.

> **Maintainer note:** If Private Vulnerability Reporting is not yet enabled in repository settings, please reach out to `@mufeezqadri` on GitHub before disclosing details publicly.

## Scope & Security-Sensitive Areas

We especially appreciate responsible reports concerning:

- **Keychain & Credential Storage:** Handling of user-provided API keys (e.g., Gemini key in `SecretStore.swift`).
- **Local IPC & Hooks:** The local Unix domain socket (`~/Library/Application Support/Mochi/clones.sock`) and `mochi-hook` helper (`Sources/MochiHook/`).
- **Clipboard & Privacy:** Concealed/transient pasteboard filtering (`org.nspasteboard.ConcealedType`, `TransientType`, 1Password markers) and permission boundaries.
- **App Updates & Packaging:** Sparkle EdDSA update verification (`SUPublicEDKey` / `appcast.xml`) and bundled helpers (`MediaRemoteAdapter.framework`).

## What to Expect

- We will acknowledge receipt of your report as soon as possible and work with you to validate and address confirmed issues before public disclosure.
- Please do not test vulnerabilities against other users or third-party services (such as Gemini or LRCLIB) beyond reproducing the issue locally.
