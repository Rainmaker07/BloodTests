# Vialog

A blood test tracker for iPhone (iOS 26 or later), written in SwiftUI with Liquid Glass. Two or more people can each keep their own tests, see what is in range, and follow each marker over time.

**This repository is public.** Never commit lab reports, backups or signing keys.

## How it works

- `Vialog/Core`: data, unit conversion, ranges, report parsing and encrypted backup
- `Vialog/Resources/markers.txt`: the built-in markers, one per line
- `Vialog/Resources/advice.txt`: general information on low and high values, one line per marker and side
- `Vialog/Resources/diet.txt`: nutrients that are harder to get on some diets
- `Vialog/Resources/intakes.txt`: supplements and medicines, and what they do to blood values
- `Vialog/Resources/factors.txt`: facts that depend on sex, age or ethnic background, each with its source
- `Config/Info.plist`: the file type for a shared person. Xcode adds the other keys from the build settings
- `Vialog/Services`: scanning, Face ID, reminders and PDF
- `Vialog/UI`: the screens
- `Vialog/Icons`: the app icon and two alternatives
- `VialogTests`: tests for the core

Values are stored as printed on the report. The range used for a result is, in order: the one from the report, your own, then the automatic one. Automatic ranges are typical adult values and common decision limits. They have not been medically reviewed. The printed range is also compared with published limits (WHO, ADA, ESC/EAS, KDIGO) where they exist, or else the typical range. This never changes a result's status. Vialog does not diagnose.

The assessments are fixed texts chosen by fixed rules (`Assessment.swift` for one marker, `Overview.swift` for results that fit together). They are general information for adults, based on public guidance, and have not been medically reviewed. No AI is involved. Texts follow the person's sex and diet: `[f:...]` or `[vegan:...]` marks parts that are only shown to people they fit (`Audience.swift`).

A person can be sent to another phone as an encrypted file (`PersonFile.swift`), which is merged there without duplicates.

Original reports are kept only if "Keep the original report" is on. They lie in `vialog.reports` next to the data (`ReportFiles.swift`), protected in the same way, and are left out of a shared person unless the sender includes them.

`NextTests.swift` holds the fixed rules for "What to test next", and `IntakeAdvice.swift` those that compare results with what someone takes. They are not medically reviewed.

The app is in English and German and follows the phone's language. German texts are in `Vialog/Resources`: screens in `de.lproj`, markers and advice in the `.de.txt` files.

All data stays on the phone. The app makes no network requests.

## Building

The workflow in `.github/workflows/ios.yml` does not run on ordinary pushes. It runs when `.github/run-request.txt` changes on the working branch, or by hand from the Actions tab once the workflow is on the default branch.

- `build` compiles the app and runs the tests. It needs no Apple account.
- `testflight` does the same, then signs and uploads.

## Setting up TestFlight

1. **App ID.** At developer.apple.com, under Certificates, Identifiers & Profiles, register the App ID `com.rainmaker07.vialog`. If you prefer another, register that and add it in GitHub as a repository variable named `APP_BUNDLE_ID`.
2. **App entry.** In App Store Connect, under Apps, create a new iOS app with that App ID and the name Vialog.
3. **Key.** In App Store Connect, under Users and Access, Integrations, create a team key with the Admin role. Download the `.p8` file. Apple lets you download it only once.
4. **Secrets.** In GitHub, under Settings, Secrets and variables, Actions, add these repository secrets:

| Secret | Value |
|---|---|
| `ASC_KEY_P8` | The full text of the `.p8` file |
| `ASC_KEY_ID` | The key's ID |
| `ASC_ISSUER_ID` | The issuer ID shown above the list of keys |
| `APPLE_TEAM_ID` | Your team ID, under Membership details at developer.apple.com |

5. **Testers.** In App Store Connect, add your partner under Users and Access, then add both of you to an internal testing group in the app's TestFlight tab.

A TestFlight build works for up to 90 days. Make a backup in the app before it expires.
