#!/usr/bin/env bash
# Builds build/DDCKeys.app, with the ddckeys command inside it at Contents/Helpers/ddckeys, and signs it.
#   --install  copies the app to /Applications, links ddckeys onto your PATH and relaunches the app
#   --zip      also writes build/DDCKeys-<version>.zip for a GitHub release
#
# Signing identity: $DDCKEYS_SIGN_ID, else the first "Apple Development" identity in the
# keychain, else ad hoc ("-"). A stable identity keeps the Accessibility grant across rebuilds;
# an ad hoc signature changes with every build, so macOS asks again.
set -euo pipefail
cd "$(dirname "$0")/.."

mode=
case "${1:-}" in
  "") ;;
  --install|--zip) mode=${1#--} ;;
  *) echo "usage: scripts/bundle.sh [--install | --zip]" >&2; exit 2 ;;
esac

swift build -c release --product DDCKeysApp
swift build -c release --product ddckeys
bin=$(swift build -c release --show-bin-path)

tag=$(git describe --tags --abbrev=0 2>/dev/null || true)
version=${tag#v}
version=${version:-0.1.0}
build=$(git rev-list --count HEAD 2>/dev/null || echo 0)

app=build/DDCKeys.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
cp "$bin/DDCKeysApp" "$app/Contents/MacOS/DDCKeys"
cp "$bin/ddckeys" "$app/Contents/Helpers/ddckeys"
cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>dev.ashrk.ddckeys</string>
  <key>CFBundleName</key>
  <string>DDCKeys</string>
  <key>CFBundleExecutable</key>
  <string>DDCKeys</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$version</string>
  <key>CFBundleVersion</key>
  <string>$build</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

identity=${DDCKEYS_SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ { print $2; exit }')}
identity=${identity:--}
# The nested command must be signed before the app that contains it.
codesign --force --timestamp=none --sign "$identity" "$app/Contents/Helpers/ddckeys"
codesign --force --timestamp=none --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "Built $app $version ($build), signed by: $identity"

if [[ $mode == zip ]]; then
  zip=build/DDCKeys-$version.zip
  rm -f "$zip"
  ditto -c -k --keepParent "$app" "$zip"
  echo "Wrote $zip"
fi

if [[ $mode == install ]]; then
  if pkill -x DDCKeys; then
    while pgrep -x DDCKeys >/dev/null; do sleep 0.2; done
  fi
  rm -rf /Applications/DDCKeys.app
  ditto "$app" /Applications/DDCKeys.app

  cli_dir=/opt/homebrew/bin
  if [[ ! -w $cli_dir ]]; then
    cli_dir=$HOME/.local/bin
    mkdir -p "$cli_dir"
  fi
  ln -sf /Applications/DDCKeys.app/Contents/Helpers/ddckeys "$cli_dir/ddckeys"

  open /Applications/DDCKeys.app
  echo "Installed /Applications/DDCKeys.app and $cli_dir/ddckeys"
  case ":$PATH:" in
    *":$cli_dir:"*) ;;
    *) echo "Note: $cli_dir is not on your PATH" ;;
  esac
fi
