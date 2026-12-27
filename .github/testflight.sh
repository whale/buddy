#!/usr/bin/env bash
# The steps of .github/workflows/testflight.yml.
#
#   testflight.sh check     Stops when a secret or the branch isn't there. Hands on the commit and
#                           the build number.
#   testflight.sh entry     Stops when App Store Connect has no such app. Hands on Apple's number for it.
#   testflight.sh build     In the version to send: builds the app for iPhones, without any key.
#   testflight.sh inspect   Stops when the app is another app, or has what TestFlight refuses.
#   testflight.sh sign      Signs the app for the App Store, on a Mac that never runs the branch's own
#                           code. Sending it is up to app-store-connect.mjs.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)

# ---- This app ----

folder=ios project=Buddy.xcodeproj scheme=Buddy product=Buddy.app
# The only app this may send: the app itself, then what is inside it.
bundles=(fyi.whale.buddy)
# For each of those, what it has to be allowed to do (its entitlements), as a question for jq.
rights=(true)
# iPhone and iPad, like every version so far: XcodeGen's own setting wins from the "1" in ios/project.yml.
devices='[1,2]'
# Secrets it needs besides Apple's.
extra=(BUDDY_CLOUD_URL BUDDY_CLOUD_ANON_KEY)

# Before the build: Buddy Cloud's address and public key go in, as in ios/fastlane/Fastfile. Without them
# it would be the open edition, and sync would stop on every iPhone that installs it. They aren't keys to
# keep: every copy of Buddy has them inside.
prepare() {
  local file=Buddy/Sources/Sync/BuddyCloud.swift
  perl -pi -e 's/(static let url: String\? = )nil/$1"$ENV{BUDDY_CLOUD_URL}"/; s/(static let anon: String\? = )nil/$1"$ENV{BUDDY_CLOUD_ANON_KEY}"/' "$file"
}

# After it: they have to be in the finished app.
verify() {
  grep -qF -- "${BUDDY_CLOUD_URL:?}" "$app/Buddy" && grep -qF -- "${BUDDY_CLOUD_ANON_KEY:?}" "$app/Buddy" ||
    stop "Nothing was sent, because Buddy Cloud isn't in this app, so sync would stop."
}

# ---- From here on the same in every app ----

archive=${RUNNER_TEMP:?}/app.xcarchive
app=$archive/Products/Applications/$product

stop() {
  echo "::error::$1"
  echo "$1" >> "$GITHUB_STEP_SUMMARY"
  exit 1
}

check() {
  local name missing='' commit
  local names=(APPLE_API_KEY APPLE_API_ISSUER APPLE_API_KEY_P8 APPLE_TEAM_ID ${extra[@]+"${extra[@]}"})
  [ "$SIGNING" = cloud ] || names+=(IOS_DISTRIBUTION_P12 IOS_DISTRIBUTION_PASSWORD IOS_PROFILES)
  for name in "${names[@]}"; do
    [ "${!name}" = true ] || missing+=" $name"
  done
  [ -z "$missing" ] || stop "Nothing was built or sent, because this repository doesn't have these secrets yet:$missing. A chat on Whale's Mac adds them (docs/TESTFLIGHT.md, Setup)."

  # The answer has to be that exact branch, so a pull request from a copy can't slip in.
  commit=$(gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/$BRANCH" 2>/dev/null |
    jq -r --arg ref "refs/heads/$BRANCH" 'select(.ref? == $ref) | .object.sha') || true
  [ -n "$commit" ] || stop "Nothing was built or sent, because this repository has no branch named \"$BRANCH\"."
  echo "commit=$commit" >> "$GITHUB_OUTPUT"
  echo "build=$(number)" >> "$GITHUB_OUTPUT"
}

# The day and time as one whole number, like 2612271840 (UTC): higher than every build before it, however
# that one was sent. No point in it, because the old way (fastlane) adds 1 to the latest number, and an
# app that reads its own number expects a whole one.
number() { date -u +%y%m%d%H%M; }

entry() {
  local id
  id=$(node "$here/app-store-connect.mjs" app "${bundles[0]}")
  echo "app=$id" >> "$GITHUB_OUTPUT"
}

build() {
  cd "$folder"
  prepare
  brew install --quiet xcodegen
  xcodegen generate

  # Signed for nobody yet ("-"), the way Xcode Cloud does it. That needs no key, and it keeps what the
  # app is allowed to do for the real signature. Signing for development here would make a new
  # certificate at Apple on every run, until Apple refuses more.
  xcodebuild archive -project "$project" -scheme "$scheme" -configuration Release \
    -destination 'generic/platform=iOS' -archivePath "$archive" -derivedDataPath build \
    CURRENT_PROJECT_VERSION="$BUILD" DEVELOPMENT_TEAM="$APPLE_TEAM_ID" \
    CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY=- AD_HOC_CODE_SIGNING_ALLOWED=YES |
    xcbeautify --renderer github-actions
  inspect
  tar -C "$RUNNER_TEMP" -cf "$RUNNER_TEMP/app.tar" "${archive##*/}"
}

# plist <key> <folder>: a value from its Info.plist. Fails when it isn't there.
plist() { plutil -extract "$1" raw -o - "$2/Info.plist" 2>/dev/null; }

# allowed <app or extension>: what its signature allows it to do (its entitlements), as JSON.
allowed() {
  local list
  list=$(codesign -d --entitlements - --xml "$1" 2>/dev/null | plutil -convert json -o - - 2>/dev/null) || list='{}'
  echo "$list"
}

inspect() {
  local bundle version i found=()
  [ -d "$archive" ] || tar -C "$RUNNER_TEMP" -xf "$RUNNER_TEMP/app.tar"
  version=$(plist CFBundleShortVersionString "$app") || version=''
  [[ $version =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || stop "Nothing was sent, because the app's version isn't one to three numbers."
  echo "version=$version" >> "$GITHUB_OUTPUT"
  for bundle in "$app" "$app"/PlugIns/*.appex "$app"/Frameworks/*.framework; do
    [ -d "$bundle" ] || continue
    [ "$(plist CFBundleVersion "$bundle")" = "$BUILD" ] && [ "$(plist CFBundleShortVersionString "$bundle")" = "$version" ] ||
      stop "Nothing was sent, because ${bundle##*/} doesn't have version $version ($BUILD)."
    # Apple wants one in every part that uses UserDefaults. Simpler: one in each.
    # https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api
    [ -e "$bundle/PrivacyInfo.xcprivacy" ] ||
      stop "Nothing was sent, because ${bundle##*/} has no privacy list (PrivacyInfo.xcprivacy). A branch from before this workflow needs main merged into it first."
    [[ $bundle == *.framework ]] || found+=("$(plist CFBundleIdentifier "$bundle")")
  done
  [ "${found[*]}" = "${bundles[*]}" ] ||
    stop "Nothing was sent, because this is another app: ${found[*]} instead of ${bundles[*]}."
  i=0
  for bundle in "$app" "$app"/PlugIns/*.appex; do
    [ -d "$bundle" ] || continue
    jq -e "${rights[i]}" <<< "$(allowed "$bundle")" >/dev/null ||
      stop "Nothing was sent, because ${bundle##*/} lost something it has to be allowed to do (rights, at the top of .github/testflight.sh)."
    i=$((i + 1))
  done
  plist CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName "$app" >/dev/null ||
    stop "Nothing was sent, because the app has no icon."
  [ "$(plist ITSAppUsesNonExemptEncryption "$app")" = false ] ||
    stop "Nothing was sent, because the app doesn't answer Apple's question about encryption."
  [ "$(plutil -extract UIDeviceFamily json -o - "$app/Info.plist")" = "$devices" ] ||
    stop "Nothing was sent, because the app is for other devices (iPhone, iPad) than before."
  verify
  echo "This is $product $version ($BUILD)."
}

sign() {
  local options='{"signingStyle": "automatic"}' key=()
  umask 077
  secret=$(mktemp -d "$RUNNER_TEMP/secret.XXXXXX")
  trap clean EXIT
  if [ "$SIGNING" = cloud ]; then
    printf '%s\n' "$APPLE_API_KEY_P8" > "$secret/AuthKey.p8"
    unset APPLE_API_KEY_P8
    key=(-allowProvisioningUpdates -authenticationKeyPath "$secret/AuthKey.p8"
      -authenticationKeyID "$APPLE_API_KEY" -authenticationKeyIssuerID "$APPLE_API_ISSUER")
  else
    certificate
    options=$(profiles)
  fi
  jq --arg team "$APPLE_TEAM_ID" \
    '. + {method: "app-store-connect", destination: "export", teamID: $team, manageAppVersionAndBuildNumber: false}' \
    <<< "$options" | plutil -convert xml1 -o "$secret/export.plist" -
  # Nothing after it on the line: a pipe would hide that it failed.
  xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$secret/export.plist" \
    -exportPath "$secret/export" ${key[@]+"${key[@]}"} ||
    stop "Nothing was sent, because the app couldn't be signed. The reason is in the lines above, and docs/TESTFLIGHT.md (When it stops) says what helps."
  mv "$secret"/export/*.ipa "$RUNNER_TEMP/app.ipa"
  compare
}

# The signature has to allow everything the app was built with. Push messages change from "development"
# to "production" on the way: https://developer.apple.com/documentation/bundleresources/entitlements/aps-environment
compare() {
  local bundle signed
  unzip -q "$RUNNER_TEMP/app.ipa" -d "$secret/signed"
  for bundle in "$app" "$app"/PlugIns/*.appex; do
    [ -d "$bundle" ] || continue
    signed=$secret/signed/Payload/${bundle#"${app%/*}/"}
    jq -en --argjson was "$(allowed "$bundle")" --argjson is "$(allowed "$signed")" --arg id ".$(plist CFBundleIdentifier "$bundle")" '
      ($is["application-identifier"] // "" | endswith($id)) and $is["get-task-allow"] != true and
      ($was | del(.["application-identifier"], .["get-task-allow"])
        | if has("aps-environment") then .["aps-environment"] = "production" else . end
        | to_entries | all(.value as $old | $is[.key] | if type == "array" then $old - . == [] else . == $old end))' >/dev/null ||
      stop "Nothing was sent, because ${bundle##*/} isn't allowed to do everything any more now that it's signed. Built with: $(allowed "$bundle"). Signed with: $(allowed "$signed")."
  done
}

# Puts Apple's certificate in a keychain of its own, only for this run.
certificate() {
  local password
  password=$(openssl rand -hex 20)
  keychain=$secret/signing.keychain-db
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 3600 "$keychain"
  security unlock-keychain -p "$password" "$keychain"
  base64 --decode <<< "$IOS_DISTRIBUTION_P12" > "$secret/certificate.p12"
  security import "$secret/certificate.p12" -P "$IOS_DISTRIBUTION_PASSWORD" -f pkcs12 -k "$keychain" -T /usr/bin/codesign ||
    stop "Nothing was sent, because the certificate and its password don't fit. A chat on Whale's Mac runs the setup again (docs/TESTFLIGHT.md, Setup)."
  security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
  security list-keychains -d user -s "$keychain" login.keychain-db
  unset IOS_DISTRIBUTION_P12 IOS_DISTRIBUTION_PASSWORD
}

# Puts the profiles where Xcode looks for them, and prints which one belongs to which bundle ID.
profiles() {
  local folder="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
  local line file=$secret/profile id name uuid map='{}' bundle
  mkdir -p "$folder"
  while read -r line; do
    base64 --decode <<< "$line" > "$file"
    security cms -D -i "$file" -o "$file.plist"
    uuid=$(plutil -extract UUID raw -o - "$file.plist")
    name=$(plutil -extract Name raw -o - "$file.plist")
    id=$(plutil -extract Entitlements.application-identifier raw -o - "$file.plist")
    echo "$folder/$uuid.mobileprovision" >> "$secret/installed"
    mv "$file" "$folder/$uuid.mobileprovision"
    map=$(jq --arg id "${id#*.}" --arg name "$name" '.[$id] = $name' <<< "$map")
  done <<< "$IOS_PROFILES"
  for bundle in "${bundles[@]}"; do
    jq -e --arg id "$bundle" 'has($id)' <<< "$map" >/dev/null ||
      stop "Nothing was sent, because there is no profile for $bundle. A chat on Whale's Mac runs the setup again (docs/TESTFLIGHT.md, Setup)." >&2
  done
  jq '{signingStyle: "manual", signingCertificate: "Apple Distribution", provisioningProfiles: .}' <<< "$map"
}

# Runs at the end, whatever happened before.
clean() {
  local file
  [ -z "${keychain:-}" ] || security delete-keychain "$keychain" || true
  if [ -f "$secret/installed" ]; then
    while read -r file; do rm -f "$file"; done < "$secret/installed"
  fi
  rm -rf "$secret"
}

case ${1:-} in
  check | entry | build | inspect | sign) "$1" ;;
  *) echo "Use: testflight.sh check | entry | build | inspect | sign" >&2; exit 2 ;;
esac
