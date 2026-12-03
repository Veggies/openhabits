#!/bin/sh
# Builds the Mac app for direct download (Homebrew and GitHub releases):
# signed with Developer ID, notarized by Apple, and zipped, with Sparkle
# so it can update itself (see apps/apple/project-direct.yml). It writes
# deploy/macos/appcast.xml, which tells copies already out there about the
# new version. Then, with --upload, attaches the zip to the GitHub release
# for this version.
#
# One-time setup: store notarization credentials in the keychain as the
# "openhabits" profile (an app-specific password from account.apple.com):
#   xcrun notarytool store-credentials openhabits \
#     --apple-id <your Apple ID> --team-id JK252Z5J39
# and make the key that signs updates, once, with Sparkle's generate_keys
# (it keeps the private key in the keychain and prints the public one for
# SUPublicEDKey in project-direct.yml). Back the private key up with
# `generate_keys -x <file>`: without it, copies out there can't be updated.
#
# Usage: tool/release_mac.sh [--upload]
set -e
cd "$(dirname "$0")/../apps/apple"

version=$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
build=$(sed -n 's/^ *CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml)
if grep -q REPLACE_WITH_SPARKLE_PUBLIC_KEY project-direct.yml; then
  echo "Set SUPublicEDKey in project-direct.yml first (see the top of this script)." >&2
  exit 1
fi
out=build/release
zip="OpenHabits-$version-macOS.zip"
rm -rf "$out"
mkdir -p "$out"

echo "Building OpenHabits $version for macOS…"
xcodegen -q --spec project-direct.yml
# Packages go in a known place, so sign_update (below) can be found.
xcodebuild archive -scheme OpenHabits -destination 'generic/platform=macOS' \
  -archivePath "$out/OpenHabits.xcarchive" -clonedSourcePackagesDirPath "$out/packages" \
  -allowProvisioningUpdates -quiet

cat > "$out/export.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>developer-id</string>
<key>teamID</key><string>JK252Z5J39</string>
<key>signingStyle</key><string>automatic</string>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$out/OpenHabits.xcarchive" -exportPath "$out" \
  -exportOptionsPlist "$out/export.plist" -allowProvisioningUpdates -quiet

echo "Notarizing (usually a few minutes)…"
ditto -c -k --keepParent "$out/OpenHabits.app" "$out/upload.zip"
xcrun notarytool submit "$out/upload.zip" --keychain-profile openhabits --wait
xcrun stapler staple "$out/OpenHabits.app"
spctl -a -vv "$out/OpenHabits.app"

ditto -c -k --keepParent "$out/OpenHabits.app" "$out/$zip"
sha=$(shasum -a 256 "$out/$zip" | cut -d' ' -f1)
echo "Built $out/$zip"
echo "sha256 $sha"

# Signs the zip with the update key, so copies out there only install a zip
# made here, and lists it in the appcast.
sign_update=$(find "$out/packages/artifacts" -name sign_update -type f | head -n 1)
signature=$("$sign_update" "$out/$zip")
cat > ../../deploy/macos/appcast.xml <<EOF
<?xml version="1.0" encoding="utf-8"?>
<!-- Where copies of the Mac app from GitHub or Homebrew look for a new
     version (Sparkle's "appcast"). tool/release_mac.sh rewrites it for each
     release; commit it once the zip is attached to the release. -->
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>OpenHabits</title>
    <item>
      <title>OpenHabits $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>https://github.com/Veggies/openhabits/releases/tag/v$version</sparkle:fullReleaseNotesLink>
      <enclosure url="https://github.com/Veggies/openhabits/releases/download/v$version/$zip" $signature type="application/octet-stream"/>
    </item>
  </channel>
</rss>
EOF
echo "Wrote deploy/macos/appcast.xml. Commit it after the zip is attached to the release."

if [ "$1" = "--upload" ]; then
  gh release upload "v$version" "$out/$zip" --clobber
  echo "Attached to the v$version release."
fi
