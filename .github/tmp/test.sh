#!/bin/bash
# Temporary. Calls no Apple server, and knows no key.
W=$PWD/workflow; A=$PWD/app; F=$W/.github/testflight.sh; export GITHUB_STEP_SUMMARY=/dev/null
PATH=$W/.github/tmp/bin:$PATH
export APPLE_TEAM_ID=9QDAAYWU9X BUDDY_CLOUD_URL=https://pretend-project-for-a-test.example BUDDY_CLOUD_ANON_KEY=pretend_publishable_0123456789
sec() { echo; echo "=== $* ($(date +%T))"; }
fresh() { rm -rf "$RUNNER_TEMP/app.xcarchive"; tar -C "$RUNNER_TEMP" -xf "$RUNNER_TEMP/app.tar"; }
P=$(ls -d "$RUNNER_TEMP"/app.xcarchive/Products/Applications/*.app 2>/dev/null)
fails=0
yes() { if "${@:2}" > /tmp/out 2>&1; then echo "ok      $1: $(tail -1 /tmp/out)"; else echo "WRONG   $1"; tail -30 /tmp/out; fails=1; fi; }
no() { if "${@:2}" > /tmp/out 2>&1; then echo "WRONG   $1 went through"; tail -5 /tmp/out; fails=1; else echo "ok      $1: $(grep '::error::' /tmp/out | tail -1)"; fi; }
sec versions; sw_vers; /usr/bin/xcodebuild -version; bash --version | head -1; jq --version
sec build; BUILD=$(date -u +%y%m%d%H%M); export BUILD
( cd "$A" && "$F" build ) > /tmp/build 2>&1; code=$?; tail -25 /tmp/build; echo "exit $code, warnings: $(grep -c '::warning' /tmp/build)"; [ $code = 0 ] || { grep '::error' /tmp/build | head; exit 1; }
git -C "$A" status --short
P=$(ls -d "$RUNNER_TEMP"/app.xcarchive/Products/Applications/*.app)
sec "what is inside"; plutil -p "$P/Info.plist"; ls "$P" "$P/PlugIns" "$P/Frameworks" 2>/dev/null
for b in "$P" "$P"/PlugIns/*.appex; do [ -d "$b" ] && { echo "$b"; codesign -d --entitlements - --xml "$b" 2>/dev/null | plutil -convert json -r -o - -; echo; }; done
for b in "$P" "$P"/PlugIns/*.appex "$P"/Frameworks/*.framework; do [ -d "$b" ] || continue; n=$(plutil -extract CFBundleExecutable raw -o - "$b/Info.plist"); echo "$n uses: $(nm -u "$b/$n" 2>/dev/null | grep -E '_(OBJC_CLASS_\$_NSUserDefaults|stat|fstat|lstat|fstatat|getattrlist|statfs|statvfs|fstatfs|mach_absolute_time|NSFileCreationDate|NSFileModificationDate|NSFileSystemFreeSize|NSFileSystemSize|NSURL(Creation|ContentModification)DateKey|NSURLVolume.*Capacity.*)$' | tr '\n' ' ')"; done
du -sh "$RUNNER_TEMP/app.tar"
sec "on another machine"; rm -rf "$RUNNER_TEMP/app.xcarchive"
yes inspect "$F" inspect
p() { plutil "$@" "$P/Info.plist"; }
p -replace CFBundleIdentifier -string com.example.other; no "another app" "$F" inspect; fresh
p -replace CFBundleVersion -string 52; no "another number" "$F" inspect; fresh
p -replace CFBundleShortVersionString -string 1.0b2; no "a strange version" "$F" inspect; fresh
p -remove ITSAppUsesNonExemptEncryption; no "no encryption answer" "$F" inspect; fresh
p -replace UIDeviceFamily -json '[1]'; no "for other devices" "$F" inspect; fresh
p -remove CFBundleIcons; no "no icon" "$F" inspect; fresh
rm "$P/PrivacyInfo.xcprivacy"; no "no privacy list" "$F" inspect; fresh
mkdir -p "$P/PlugIns/X.appex"; p -convert xml1 -o "$P/PlugIns/X.appex/Info.plist"; cp "$P/PrivacyInfo.xcprivacy" "$P/PlugIns/X.appex/"; no "something extra inside" "$F" inspect; fresh
[ ! -d "$P/PlugIns" ] || { rm -rf "$P/PlugIns"; no "the extension is gone" "$F" inspect; fresh; }
[ -z "$(ls -d "$P"/Frameworks/*.framework 2>/dev/null)" ] || { rm "$(ls -d "$P"/Frameworks/*.framework | head -1)/PrivacyInfo.xcprivacy"; no "no privacy list in the framework" "$F" inspect; fresh; }
if codesign -d --entitlements - --xml "$P" 2>/dev/null | grep -q '<key>'; then codesign -f -s - "$P" 2>/dev/null; no "nothing allowed" "$F" inspect; fresh; fi
. "$W/.github/tmp/own.sh"
sec "signing, with a throwaway certificate"; D=$(mktemp -d)
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$D/k" -out "$D/c" -days 30 -subj "/CN=Apple Distribution: Throwaway/OU=TEAM" 2>/dev/null
export IOS_DISTRIBUTION_PASSWORD=pretend SIGNING=certificate
IOS_DISTRIBUTION_P12=$(openssl pkcs12 -export -in "$D/c" -inkey "$D/k" -passout pass:pretend | base64); export IOS_DISTRIBUTION_P12
profile() { cat > "$D/p" <<X
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>Name</key><string>Pretend $1</string><key>UUID</key><string>$(uuidgen)</string><key>Entitlements</key><dict><key>application-identifier</key><string>TEAM.$1</string></dict></dict></plist>
X
openssl smime -sign -binary -nodetach -in "$D/p" -signer "$D/c" -inkey "$D/k" -outform DER 2>/dev/null | base64 | tr -d '\n'; echo; }
IOS_PROFILES=$(for id in $(plutil -extract CFBundleIdentifier raw -o - "$P/Info.plist") $(for x in "$P"/PlugIns/*.appex; do [ ! -d "$x" ] || plutil -extract CFBundleIdentifier raw -o - "$x/Info.plist"; done); do profile "$id"; done); export IOS_PROFILES
yes sign "$F" sign; cat /tmp/out; ls -la "$RUNNER_TEMP"; security list-keychains -d user; ls "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
IOS_DISTRIBUTION_PASSWORD=wrong no "the wrong password" "$F" sign
IOS_PROFILES=$(profile com.example.other) no "no profile" "$F" sign
export SIGNING=cloud APPLE_API_KEY=K APPLE_API_ISSUER=I APPLE_API_KEY_P8=pretend
yes "cloud" "$F" sign
if codesign -d --entitlements - --xml "$P" 2>/dev/null | grep -q '<key>'; then LOSE=1 no "allowed less after signing" "$F" sign; fi
if codesign -d --entitlements - --xml "$P" 2>/dev/null | grep -q aps-environment; then KEEPDEV=1 no "push still for development" "$F" sign; fi
echo "left behind: $(ls "$RUNNER_TEMP" | grep -c secret)"
type more >/dev/null 2>&1 && [ "$(type -t more)" = function ] && more
exit $fails
