#!/usr/bin/env bash
# Cut an iOS TestFlight build AND CONFIRM it landed at the source of truth.
#
# The fallback since 2026-12-27: versions for Whale go out from GitHub's Macs (docs/TESTFLIGHT.md). This
# one needs a Mac with Xcode signed in, and is the only one that reaches the Friends group. Never run the
# two at the same time: this one announces Apple's newest build to friends, and that could be Whale's.
#
# Why this exists (2026-07-19): fastlane's success was reported when it hadn't
# succeeded — twice — because the command was piped (`| tail`) or had a trailing
# `; echo`, so the exit code read belonged to the wrong command. And "fastlane
# uploaded" ≠ "visible on TestFlight" (Apple processes for a few minutes). This
# wrapper removes both traps: it runs fastlane un-piped (real exit code), then
# POLLS App Store Connect until a genuinely NEW build appears — or fails loudly.
#
# Usage:  pnpm ios:beta
set -euo pipefail
cd "$(dirname "$0")/.."
ASC="node scripts/buddy-asc-builds.mjs"

# Tell running iPhones a newer build exists (their "Update ready" banner → TestFlight).
# A tiny PUBLIC file, no secret: ios-latest.json on the `ios-build` PRE-release of the public
# repo. A pre-release is never GitHub's "latest", so the Mac updater's
# releases/latest/download/latest.json is untouched. Skipped for internal-only builds (the
# Friends group wouldn't have them). Never fails the release: the build is already live.
publish_ios_pointer() {
  local line="$1" build version tmp
  if [ "${BETA_INTERNAL_ONLY:-}" = "1" ]; then echo "▸ internal-only build — not announcing it to iPhones."; return 0; fi
  build="$(printf '%s' "$line" | awk '{print $2}')"
  version="$(printf '%s' "$line" | awk '{print $3}' | sed 's/^v//')"
  case "$build" in ''|*[!0-9]*) echo "⚠️  couldn't read the build number from: $line — iPhones won't see a banner for it."; return 0 ;; esac
  tmp="$(mktemp -d)" || { echo "⚠️  no temp folder — iPhones won't see a banner for build $build."; return 0; }
  printf '{"build":%s,"version":"%s"}\n' "$build" "$version" > "$tmp/ios-latest.json"
  if ! gh release view ios-build >/dev/null 2>&1; then
    gh release create ios-build --prerelease --latest=false --title "iOS build pointer" \
      --notes "Not a Mac release. Holds ios-latest.json, which tells the iPhone app a newer TestFlight build exists." || true
  fi
  if gh release upload ios-build "$tmp/ios-latest.json" --clobber; then
    echo "▸ iPhones will now offer build $build (ios-latest.json updated)."
  else
    echo "⚠️  couldn't update ios-latest.json — iPhones won't see a banner for build $build."
  fi
  rm -rf "$tmp"
}

echo "▸ baseline — Apple's current latest build:"
BEFORE="$($ASC | head -1 || true)"
echo "    ${BEFORE:-<none>}"

echo "▸ building + uploading (fastlane beta) — real exit code, no pipe…"
if ! ( cd ios && fastlane beta ); then
  echo "❌ fastlane beta FAILED — nothing uploaded. Do NOT report a release."
  exit 1
fi

echo "▸ fastlane says uploaded. Confirming with Apple (upload ≠ live — it processes)…"
for i in $(seq 1 20); do
  AFTER="$($ASC | head -1 || true)"
  if [ -n "$AFTER" ] && [ "$AFTER" != "$BEFORE" ]; then
    echo "✅ CONFIRMED on TestFlight by App Store Connect:"
    echo "    $AFTER"
    publish_ios_pointer "$AFTER"
    exit 0
  fi
  sleep 60
done

echo "⚠️  Uploaded, but Apple has NOT shown a new build after ~20 min."
echo "    Do NOT tell the user it's live yet — check App Store Connect / re-run the poll."
exit 1
