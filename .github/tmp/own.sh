# Only for Buddy: the cloud values, and what happens to an app that is allowed more than Buddy (the other
# apps are), tried here on a copy.
sec "Buddy Cloud"; BUDDY_CLOUD_URL=https://another-project.example no "the open edition" "$F" inspect
more() {
  sec "a copy that is allowed more"; rm -rf "$RUNNER_TEMP"/app.* /tmp/copy; cp -R "$A" /tmp/copy; cd /tmp/copy && git checkout -q . || return
  cat > ios/More.entitlements <<X
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>aps-environment</key><string>development</string><key>com.apple.security.application-groups</key><array><string>group.example.pretend</string></array><key>keychain-access-groups</key><array><string>\$(AppIdentifierPrefix)example.pretend.shared</string></array></dict></plist>
X
  perl -pi -e 's/^(\s+)PRODUCT_BUNDLE_IDENTIFIER: fyi.whale.buddy$/$&\n$1CODE_SIGN_ENTITLEMENTS: More.entitlements/' ios/project.yml
  F=$W/.github/more.sh
  perl -pe 's/^rights=\(true\)/rights=(q(.["com.apple.security.application-groups"] == ["group.example.pretend"] and .["keychain-access-groups"] == ["9QDAAYWU9X.example.pretend.shared"] and has("aps-environment")))/; s/q\((.*)\)\)$/\x27$1\x27)/' "$W/.github/testflight.sh" > "$F"; chmod +x "$F"; grep '^rights' "$F"
  "$F" build > /tmp/build 2>&1; echo "exit $?"; tail -3 /tmp/build
  codesign -d --entitlements - --xml "$P" 2>/dev/null | plutil -convert json -r -o - -; echo
  yes "sign, allowed more" "$F" sign; codesign -d --entitlements - --xml "$P" 2>&1 | head -c 1500; echo
  LOSE=1 no "allowed less after signing" "$F" sign; KEEPDEV=1 no "push still for development" "$F" sign
  codesign -f -s - "$P" 2>/dev/null; no "nothing allowed" "$F" inspect
}
