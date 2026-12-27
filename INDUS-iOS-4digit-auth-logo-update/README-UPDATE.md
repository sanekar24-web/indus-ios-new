# INDUS iOS update — supplied INDIE logo and authentication

This package updates the existing SwiftUI prototype with the exact INDIE logo image supplied in this conversation. It replaces the previous app icon and welcome/header logo artwork.

## Startup authentication
- Face ID via iOS LocalAuthentication.
- Four-digit MPIN fallback.
- On first launch, the user creates and confirms a four-digit MPIN on the iPhone.
- The app stores only a salted verifier in the iOS Keychain; the PIN is not embedded in source code or this ZIP.
- If Face ID is unavailable or fails, the user can choose MPIN.

## GitHub upload
Replace the existing files in `INDUS-iOS-updated/INDUS-iOS` with the contents of this package's `INDUS-iOS` folder. Preserve the repository workflow path currently configured as `INDUS-iOS-updated/INDUS-iOS`. Commit the changes, then run the GitHub Actions workflow.

This is a private illustrative prototype, not a banking service. The supplied third-party logo is included only as the user's requested reference; official-brand use requires permission.
