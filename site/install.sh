#!/bin/zsh
# Installs the newest kopi release into Applications.
#   curl -fsSL https://raw.githubusercontent.com/amnotpopichu/kopi/main/site/install.sh | zsh
# Set KOPI_DRY_RUN=1 to see what it would download, or KOPI_DEST to install somewhere else.
#
# kopi is not notarized by Apple. Files fetched this way are not marked as downloaded, so macOS
# shows no warning before first opening it. Only run this if you trust the code.

main() {
  set -euo pipefail
  local repo="amnotpopichu/kopi"

  fail() { print -u2 "kopi: $1"; exit 1 }

  [[ $(uname -s) == Darwin ]] || fail "kopi runs on macOS only."
  [[ $(sysctl -n hw.optional.arm64 2>/dev/null) == 1 ]] || fail "kopi needs a Mac with Apple silicon."
  local os=$(sw_vers -productVersion)
  local major=${os%%.*} minor=${${os#*.}%%.*}
  (( major > 14 || (major == 14 && minor >= 2) )) || fail "kopi needs macOS 14.2 or later; this is $os."

  local release
  release=$(curl -fsSL --max-time 30 -H "Accept: application/vnd.github+json" \
    "https://api.github.com/repos/$repo/releases/latest") || fail "could not reach GitHub. Try again."
  local url="" digest=""
  # The first disk image and its own checksum, read as JSON with the tool macOS includes.
  field() { print -r -- "$release" | plutil -extract "assets.$1.$2" raw -o - - 2>/dev/null }
  local i=0 name
  while name=$(field $i name); do
    if [[ $name == *.dmg ]]; then
      url=$(field $i browser_download_url) || url=""
      digest=$(field $i digest) || digest=""
      break
    fi
    (( i += 1 ))
  done
  [[ $url == https://github.com/$repo/releases/download/* ]] || fail "the newest release has no disk image."
  digest=${digest#sha256:}
  [[ ${#digest} == 64 && $digest != *[^0-9a-f]* ]] || fail "the newest release has no checksum to verify."

  local dest=${KOPI_DEST:-/Applications}
  [[ -n ${KOPI_DEST:-} || -w $dest ]] || dest="$HOME/Applications"

  if [[ -n ${KOPI_DRY_RUN:-} ]]; then
    print "would download: $url"
    print "checksum:       $digest"
    print "would install:  $dest/Kopi.app"
    return 0
  fi

  work=$(mktemp -d "${TMPDIR:-/tmp}/kopi.XXXXXX")
  trap 'hdiutil detach -quiet "$work/volume" 2>/dev/null || true; rm -rf "$work"' EXIT

  print "Downloading ${url:t}"
  curl -fL --progress-bar -o "$work/Kopi.dmg" "$url" || fail "the download failed."
  [[ $(shasum -a 256 "$work/Kopi.dmg" | cut -d' ' -f1) == $digest ]] || fail "the download does not match its checksum."
  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/volume" "$work/Kopi.dmg" || fail "could not open the disk image."
  codesign --verify --strict "$work/volume/Kopi.app" || fail "the app in the disk image is damaged."

  mkdir -p "$dest"
  # Copied beside the old one first, so a failed copy leaves the working app in place.
  rm -rf "$dest/Kopi.app.new"
  ditto "$work/volume/Kopi.app" "$dest/Kopi.app.new" || fail "could not copy into $dest."
  # A running copy has to quit first, or opening the new one only brings the old one forward.
  # The process is named Kopi, and the match is case-sensitive. A trial install leaves it alone.
  if [[ -z ${KOPI_DEST:-} ]] && pkill -x Kopi 2>/dev/null; then
    repeat 50; do pgrep -x Kopi >/dev/null || break; sleep 0.1; done
    if pgrep -x Kopi >/dev/null; then
      rm -rf "$dest/Kopi.app.new"
      fail "kopi is still running. Quit it and try again."
    fi
  fi
  # The old app moves aside first, so a failed move puts it back rather than leaving no app at all.
  rm -rf "$dest/Kopi.app.old"
  [[ -e $dest/Kopi.app ]] && mv "$dest/Kopi.app" "$dest/Kopi.app.old"
  if ! mv "$dest/Kopi.app.new" "$dest/Kopi.app"; then
    [[ -e $dest/Kopi.app.old ]] && mv "$dest/Kopi.app.old" "$dest/Kopi.app"
    fail "could not install into $dest."
  fi
  rm -rf "$dest/Kopi.app.old"
  print "Installed $dest/Kopi.app"
  [[ -n ${KOPI_DEST:-} ]] || open "$dest/Kopi.app"
}

# Nothing runs unless the whole script arrived.
main "$@"
