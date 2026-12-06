#!/usr/bin/env bash
# Installs or updates DDCKeys from the latest GitHub release:
#   curl -fsSL https://raw.githubusercontent.com/0xashrk/ddckeys/main/scripts/install.sh | bash
# Puts DDCKeys.app in /Applications, links the ddckeys command onto your PATH, and starts the app.
set -euo pipefail

repo=0xashrk/ddckeys

if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
  echo "DDCKeys needs a Mac with Apple Silicon." >&2
  exit 1
fi
if (( $(sw_vers -productVersion | cut -d. -f1) < 14 )); then
  echo "DDCKeys needs macOS 14 or later." >&2
  exit 1
fi

url=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" \
  | grep -o '"browser_download_url": *"[^"]*/DDCKeys-[^"]*\.zip"' \
  | sed -E 's/.*"(https[^"]+)"/\1/' | head -1)
if [[ -z $url ]]; then
  echo "Couldn't find a DDCKeys release on github.com/$repo." >&2
  exit 1
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "Downloading ${url##*/}"
curl -fsSL "$url" -o "$tmp/DDCKeys.zip"
ditto -x -k "$tmp/DDCKeys.zip" "$tmp"

if pkill -x DDCKeys; then
  while pgrep -x DDCKeys >/dev/null; do sleep 0.2; done
fi
rm -rf /Applications/DDCKeys.app
ditto "$tmp/DDCKeys.app" /Applications/DDCKeys.app
xattr -dr com.apple.quarantine /Applications/DDCKeys.app 2>/dev/null || true

cli_dir=
for dir in /opt/homebrew/bin /usr/local/bin; do
  if [[ -d $dir && -w $dir ]]; then cli_dir=$dir; break; fi
done
if [[ -z $cli_dir ]]; then
  cli_dir=$HOME/.local/bin
  mkdir -p "$cli_dir"
fi
ln -sf /Applications/DDCKeys.app/Contents/Helpers/ddckeys "$cli_dir/ddckeys"

open /Applications/DDCKeys.app

cat <<EOF

DDCKeys is installed and running.

One more step: allow it to see the brightness keys.
  System Settings → Privacy & Security → Accessibility → turn on DDCKeys
  (If DDCKeys is already listed from an older version, remove it with − and turn the new one on.)

Then put the pointer on your external monitor and press the brightness keys.
The ddckeys command is in $cli_dir.
EOF
case ":$PATH:" in
  *":$cli_dir:"*) ;;
  *) echo "Note: $cli_dir is not on your PATH." ;;
esac
