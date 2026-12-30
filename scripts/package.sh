#!/bin/bash
# Default builds are ad hoc signed. Never pick an Apple team automatically.
set -euo pipefail
cd "$(dirname "$0")/.."
make
app=.build/package/touchvault
mkdir -p .build/package
install -m 755 .build/touchvault "$app"
version=$("$app" --version | awk '{print $2}')
kind=adhoc
if [[ -n "${TOUCHVAULT_SIGN_IDENTITY:-}" || -n "${TOUCHVAULT_NOTARY_PROFILE:-}" ]]; then
    : "${TOUCHVAULT_SIGN_IDENTITY:?Set your personal Developer ID Application identity}"
    : "${TOUCHVAULT_NOTARY_PROFILE:?Set your notarytool Keychain profile}"
    codesign --force --timestamp --options runtime --identifier io.github.jkrenge.touchvault \
        --sign "$TOUCHVAULT_SIGN_IDENTITY" "$app"
    kind=developer-id
fi
codesign --verify --strict "$app"
archive="touchvault-$version-macos-$(uname -m)-$kind.zip"
(cd .build/package && /usr/bin/zip -X -q - touchvault > "../$archive")
if [[ "$kind" == developer-id ]]; then
    xcrun notarytool submit ".build/$archive" --keychain-profile "$TOUCHVAULT_NOTARY_PROFILE" \
        --wait --output-format json > .build/notary.json
    test "$(plutil -extract status raw .build/notary.json)" = Accepted
fi
(cd .build && shasum -a 256 "$archive" > "$archive.sha256" && shasum -a 256 -c "$archive.sha256")
