# INDUS — iOS showcase project

A native SwiftUI personal-finance showcase app. It is not a bank app and has no bank integrations or payment rails. Sample balances and ledger entries are local illustrative data.

## Included
- Burgundy / warm-ivory visual system and geometric bull app icon
- Face ID entry screen (with device-authentication fallback)
- Home dashboard, privacy balance toggle, quick actions
- Savings account detail and fixed-deposit detail
- Cumulative FD example: ₹15,00,000 opened 15 Oct 2025, 6.25% p.a., quarterly compounding, maturity 15 Oct 2027
- Statement-style self-transfer ledger (Oct 2020–Oct 2025) and FD opening debit
- Searchable activity list, local-only transfer/add-entry forms, product navigation and profile

## Build requirement
This is an Xcode project, not a prebuilt IPA. It requires macOS with Xcode to compile and archive for iPhone. A Windows PC cannot natively run Xcode or produce a signed iOS app by itself. Once an IPA is built on a Mac or a suitable macOS CI service, it can be installed with Sideloadly on Windows.

## Open in Xcode
1. Open `INDUS.xcodeproj` in Xcode.
2. Select the INDUS target and set your Apple ID Team under Signing & Capabilities.
3. Confirm the bundle identifier is unique to your signing account if needed.
4. Build and run on a connected iPhone, or archive and export an IPA for sideloading.

Deployment target: iOS 17.0.

## Notes
- The sample transaction IDs use the `INDUS-SIM` prefix and are internal simulator references, not bank/UPI references.
- The app does not claim that any bank account, transfer, deposit, or payment has been verified.
- The FD maturity estimate is approximately ₹16,98,081 before tax; actual bank terms and tax treatment vary.

## Build the unsigned IPA without owning a Mac (GitHub Actions)
The repository includes `.github/workflows/build-ipa.yml` for a macOS GitHub Actions runner:
1. Create a GitHub repository and upload the contents of this project folder (the `.xcodeproj`, `INDUS` folder and `.github` folder must be at repository root).
2. Open the repository's **Actions** tab and run **Build unsigned INDUS IPA** (or push to `main`).
3. When the workflow finishes, download the `INDUS-unsigned-IPA` artifact and extract `INDUS-unsigned.ipa`.
4. Open Sideloadly on Windows, select the IPA, connect the iPhone, enter your Apple ID and click Start.

The workflow only builds an unsigned app bundle; Sideloadly performs device signing during installation. GitHub-hosted macOS runner availability and account limits are controlled by GitHub. A free Apple ID sideload is normally valid for seven days, subject to Apple's signing limits.
