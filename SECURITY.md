# Security Policy

## Supported versions

Only the latest release receives fixes. Update with
`brew upgrade --cask seoyeon1123/tap/tokenplant`, or let the in-app
updater (Sparkle) do it.

| Version | Supported |
|---------|-----------|
| 0.2.8   | ✅ |
| < 0.2.8 | ❌ |

## Reporting a vulnerability

Please **do not** open a public issue for a security problem.

Use GitHub's private reporting:
[Security → Report a vulnerability](https://github.com/seoyeon1123/tokenplant/security/advisories/new)

Expect a first reply within 7 days. If a fix is needed, it ships in the
next release and the advisory is published once users have had a chance
to update.

## What this app touches

TokenPlant is a menu-bar app that reads usage logs already on your disk.

**Reads (read-only):**

- `~/.claude/projects/**/*.jsonl` — Claude Code session logs
- `~/.codex/sessions/**/*.jsonl` — Codex session logs

It parses token counts and timestamps. It does not read prompt or
response text, and it never writes to either directory.

**Writes:**

- `~/Library/Application Support/TokenPlant/` — save file (plant state)
- `~/Library/Preferences/` — standard `UserDefaults`

**Network:**

- Growth, the shop and the garden are fully offline. No account, no
  telemetry, no analytics, no crash reporting.
- The only outbound request is the update check: Sparkle fetches
  `appcast.xml` from this repository and downloads release zips from
  GitHub Releases. You can turn it off in the app's settings.

**Keychain:** the app itself stores nothing in the Keychain. The release
signing key lives in the maintainer's Keychain only and never enters the
repository.

## Release integrity

Releases are ad-hoc signed, not Apple-notarized (TokenPlant has no paid
Developer ID). Two things to check if you care:

1. **Sparkle updates are EdDSA-signed.** Every `appcast.xml` enclosure
   carries a signature verified against the public key compiled into the
   app, so an update cannot be swapped out in transit:

   ```
   TQ4UGlNwbH3n+GB73tcGi3xXxlL4XYs/HkKesMTemRE=
   ```

2. **The Homebrew cask pins a SHA-256** of each release zip, so
   `brew install` fails if the download does not match.

Because the app is not notarized, the cask's `postflight_steps` removes
the quarantine attribute after install. If you would rather not have that
done for you, build from source instead:

```
git clone https://github.com/seoyeon1123/tokenplant
cd tokenplant && ./build-app.sh --install
```

## Scope

In scope: anything that lets TokenPlant read or transmit data beyond
what is listed above, tampering with the update channel, or local
privilege issues in the installed bundle.

Out of scope: the absence of Apple notarization (a known, documented
trade-off), and issues in Sparkle itself — report those upstream to the
[Sparkle project](https://github.com/sparkle-project/Sparkle/security).
