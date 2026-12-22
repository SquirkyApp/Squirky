#!/bin/bash
# Run directly in Terminal. Only Apple's notarytool reads the password.
set -euo pipefail
teams=$(/usr/bin/security find-identity -v -p codesigning |
    /usr/bin/sed -nE 's/^.*"Developer ID Application: .* \(([A-Z0-9]{10})\)"$/\1/p')
if [[ ! "$teams" =~ ^[A-Z0-9]{10}$ ]]; then
    echo 'Need one valid Developer ID Application identity. Check Xcode → Settings → Apple Accounts → Manage Certificates.'
    echo 'For multiple identities, follow the manual instructions in TEAM-INSTALL.md.'
    exit 1
fi
if /usr/bin/xcrun notarytool history --keychain-profile Squirky --output-format json >/dev/null 2>&1; then
    echo 'The Squirky profile is already working. No changes made.'
    exit 0
fi
echo "Confirm the signing Team ID matches your Apple Developer membership: $teams"
echo 'Use an app-specific password from account.apple.com → Sign-In and Security.'
echo 'The next step saves the validated Squirky profile in Keychain and replaces any invalid Squirky profile.'
read -r -p 'Apple Account email for this team (Return to cancel): ' account
[[ -n "$account" ]] || exit 1
/usr/bin/xcrun notarytool store-credentials Squirky --team-id "$teams" --apple-id "$account"
/usr/bin/xcrun notarytool history --keychain-profile Squirky --output-format json >/dev/null
echo 'Squirky notarization access verified. No app was uploaded.'
