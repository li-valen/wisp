#!/bin/bash
# Builds build/Wisp.app and signs it.
#
#   scripts/build.sh             build and sign
#   scripts/build.sh --install   also copy the app to /Applications
#   scripts/build.sh --share     an app for others, in build/Wisp-<version>.zip: signed ad hoc, so that no name is
#                                in it, and without the Claude plan, which is only for its owner's own use
#
# Signs with the first "Apple Development" identity in the keychain. To choose another, set WISP_SIGN_ID to its
# SHA-1 hash or name. WISP_SIGN_ID=- signs ad hoc, but then macOS asks for every permission again after each build.

set -euo pipefail

readonly ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly APP_NAME="Wisp"
readonly BUNDLE_ID="com.valen.wisp"
readonly BUILD_DIR="$ROOT/build"
readonly APP="$BUILD_DIR/$APP_NAME.app"
readonly INSTALLED_APP="/Applications/$APP_NAME.app"
readonly SELF_TEST_SECONDS=30
IS_SHARED=false

note() { printf '%s\n' "$*"; }
fail() { printf 'build.sh: %s\n' "$*" >&2; exit 1; }

usage() { sed -n '2,10s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; }

signing_identity() {
  if [[ -n "${WISP_SIGN_ID:-}" ]]; then
    printf '%s' "$WISP_SIGN_ID"
    return
  fi
  # The hash is used, not the name: two certificates can share a name.
  security find-identity -v -p codesigning | awk '/"Apple Development/ && !found { print $2; found = 1 }'
}

# codesign can name the identity in its errors, so its output is filtered before it is shown.
redact() {
  sed -E -e 's/"[^"]*"/"(identity hidden)"/g' \
    -e 's/(Apple|Mac|iPhone|3rd Party Mac|Developer ID)[A-Za-z ]*: [^:]*\([A-Z0-9]{10}\)/(identity hidden)/g' \
    -e 's/[0-9A-Fa-f]{40}/(identity hidden)/g'
}

# The bundle that SwiftMath looks for. Wisp draws with one of its twelve fonts, so the others stay out. The licenses of the
# font and of SwiftMath go along with it.
add_math() {
  local bundle="SwiftMath_SwiftMath.bundle" fonts="Contents/Resources/mathFonts.bundle" file
  mkdir -p "$APP/Contents/Resources/$bundle/$fonts"
  cp "$1/$bundle/Contents/Info.plist" "$APP/Contents/Resources/$bundle/Contents/"
  for file in KpMath-Light.otf KpMath-Light.plist OFL.txt LICENSE; do
    cp "$1/$bundle/$fonts/$file" "$APP/Contents/Resources/$bundle/$fonts/"
  done
  cp "$ROOT/THIRD_PARTY.md" "$APP/Contents/Resources/THIRD_PARTY.md"
}

assemble() {
  local bin_dir="$1"
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
  cp "$bin_dir/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
  # What a debugger wants to know names every folder of this Mac that the program was built from.
  if $IS_SHARED; then strip -S "$APP/Contents/MacOS/$APP_NAME"; fi
  cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
  cp "$BUILD_DIR/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  cp "$ROOT"/Resources/Sounds/*.wav "$APP/Contents/Resources/"
  add_math "$bin_dir"
  # The MIT license asks for its notice to travel with every copy.
  cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE"
  # The same for the natural voice. FluidAudio is linked into the program, so there is nothing else to copy or sign. Its
  # FluidAudio_LuxTtsG2pResources.bundle stays out: Wisp does not use it, and its data is partly under the GPL.
  cp "$ROOT/Resources/VOICE-LICENSES.txt" "$APP/Contents/Resources/VOICE-LICENSES.txt"
  printf 'APPL????' > "$APP/Contents/PkgInfo"
  if $IS_SHARED; then plutil -insert WispOffersPlan -bool NO "$APP/Contents/Info.plist"; fi
  plutil -lint -s "$APP/Contents/Info.plist"
  xattr -cr "$APP"
}

sign() {
  local identity="$1" output
  # No timestamp: that would contact Apple's server, and a local build does not need one.
  if ! output="$(codesign --force --options runtime --timestamp=none \
    --entitlements "$ROOT/Resources/Wisp.entitlements" --sign "$identity" "$APP" 2>&1)"; then
    if [[ "$identity" != "-" ]]; then output="${output//"$identity"/(identity hidden)}"; fi
    printf '%s\n' "$output" | redact >&2
    fail "codesign failed"
  fi
  codesign --verify --strict "$APP" 2>&1 | redact || fail "the signature does not verify"
}

self_test() {
  # The alarm stops a self-test that hangs.
  /usr/bin/perl -e 'alarm shift; exec @ARGV or die "cannot run: $!\n"' \
    "$SELF_TEST_SECONDS" "$APP/Contents/MacOS/$APP_NAME" --self-test \
    || fail "the self-test failed or took over $SELF_TEST_SECONDS seconds"
}

# Not the ones that Claude Code has started: `Wisp --mcp` opens no app, and goes on until Claude Code is quit. All lines first and no pipe: with
# pipefail, a grep that has seen enough makes whoever still writes fail, and so does a program that has just ended.
is_running() {
  local id all=""
  for id in $(pgrep -x "$APP_NAME"); do all+="$(ps -o args= -p "$id")"$'\n'; done
  grep -vqE -- ' --(mcp|do)( |$)|^$' <<< "$all"
}

check_installable() {
  if is_running; then
    fail "$APP_NAME is running. Quit it from its menu bar panel, then run this again."
  fi
  [[ -e "$INSTALLED_APP" ]] || return 0
  local installed_id
  installed_id="$(plutil -extract CFBundleIdentifier raw "$INSTALLED_APP/Contents/Info.plist" 2>/dev/null || true)"
  [[ "$installed_id" == "$BUNDLE_ID" ]] || fail "$INSTALLED_APP is a different app, so it was left alone."
}

# Nothing of whoever built it may travel along: no folder of theirs, and no certificate.
pack() {
  local version zip program="$APP/Contents/MacOS/$APP_NAME"
  if LC_ALL=C grep -aqF "$HOME/" "$program" || LC_ALL=C grep -aqF "$ROOT/" "$program"; then fail "a folder of this Mac is named in the program"; fi
  if codesign -dvv "$APP" 2>&1 | grep -q '^Authority='; then fail "a certificate is in the signature"; fi
  version="$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")"
  zip="$BUILD_DIR/$APP_NAME-$version.zip"
  rm -f "$zip"
  ditto -c -k --norsrc --keepParent "$APP" "$zip"
  note "Packed $zip"
  note "SHA-256 $(shasum -a 256 "$zip" | cut -d ' ' -f 1)"
}

install_app() {
  local incoming="$INSTALLED_APP.incoming"
  rm -rf "$incoming"
  ditto "$APP" "$incoming"
  rm -rf "$INSTALLED_APP"
  mv "$incoming" "$INSTALLED_APP"
}

main() {
  local install=false identity bin_dir
  case "${1:-}" in
    "") ;;
    --install) install=true ;;
    --share) IS_SHARED=true ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; fail "unknown option: $1" ;;
  esac
  [[ $# -le 1 ]] || fail "too many options"

  # Checked first, so that a problem shows before the build and not after it.
  if $install; then check_installable; fi
  if $IS_SHARED; then export WISP_SIGN_ID=-; fi
  identity="$(signing_identity)" || fail "could not read the signing identities"
  if [[ -z "$identity" ]]; then
    note "Create a certificate in Xcode's account settings, under Manage Certificates." >&2
    note "Or run with WISP_SIGN_ID=- to sign ad hoc." >&2
    fail "no \"Apple Development\" identity found"
  fi

  cd "$ROOT"
  note "Building..."
  swift build -c release --product "$APP_NAME"
  bin_dir="$(swift build -c release --product "$APP_NAME" --show-bin-path)"

  note "Drawing the icon..."
  mkdir -p "$BUILD_DIR"
  swift scripts/make-icon.swift "$BUILD_DIR"

  note "Assembling and signing..."
  assemble "$bin_dir"
  sign "$identity"
  self_test
  note "Built $APP"
  if $IS_SHARED; then pack; fi

  if $install; then
    install_app
    note "Installed $INSTALLED_APP"
  fi
}

main "$@"
