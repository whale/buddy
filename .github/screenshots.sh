#!/usr/bin/env bash
# Pictures of the iPhone app, shown on its pull request. The same file in every app project.
#
#   screenshots.sh take <build folder> ["name -launch argument SETTING=value" ...]
#     On the Mac, after the simulator build. Opens the app on each screen, in light and dark, and
#     saves pictures/. With no screens named it takes the first one. Use made-up content only.
#     Uses the simulator in $SIMULATOR, or picks an iPhone.
#
#   screenshots.sh show
#     On a separate small machine that never runs the app. Saves pictures/ on the `screenshots`
#     branch and keeps one comment on the pull request up to date with them. When the newest
#     version has no pictures, the comment says that the ones it shows are older.
set -eo pipefail

take() {
  local app bundle look screen word words name vars args pid file n wait=25
  app=$(find "$1/Build/Products" -maxdepth 2 -path '*-iphonesimulator/*.app' ! -name '*-Runner.app' | head -n 1)
  bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
  shift
  [ $# -gt 0 ] || set -- first-screen

  if [ -z "$SIMULATOR" ]; then
    SIMULATOR=$(xcrun simctl list devices available -j | jq -er '[.devices | to_entries[] | select(.key | contains("iOS")) | .value[] | select(.name | startswith("iPhone"))] | last | .udid')
  fi
  xcrun simctl bootstatus "$SIMULATOR" -b
  xcrun simctl status_bar "$SIMULATOR" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4
  # No "Speed up your typing" lesson over the keyboard.
  xcrun simctl spawn "$SIMULATOR" defaults write com.apple.keyboard.preferences DidShowContinuousPathIntroduction -int 1
  # A fresh copy, so nothing the tests left behind ends up in a picture.
  xcrun simctl uninstall "$SIMULATOR" "$bundle" || true
  xcrun simctl install "$SIMULATOR" "$app"

  mkdir -p pictures
  for look in light dark; do
    xcrun simctl ui "$SIMULATOR" appearance "$look"
    echo "The simulator is now $(xcrun simctl ui "$SIMULATOR" appearance)."
    n=0
    for screen; do
      n=$((n + 1))
      read -ra words <<< "$screen"
      name=${words[0]} vars=() args=()
      for word in "${words[@]:1}"; do
        case $word in
          [A-Z]*=*) vars+=("SIMCTL_CHILD_$word") ;;
          *) args+=("$word") ;;
        esac
      done
      pid=$(env "${vars[@]}" xcrun simctl launch --terminate-running-process "$SIMULATOR" "$bundle" "${args[@]}" | awk '{print $NF}')
      # The first start on a fresh simulator is slow, and iOS shows its own tips then.
      sleep "$wait"; wait=3
      file=pictures/$(printf %02d "$n")-$name-$look.png
      snap "$file"
      kill -0 "$pid" 2>/dev/null || { echo "::error::The app closed by itself on \"$name\"."; exit 1; }
      echo "$file"
    done
  done
}

# Takes the picture once the screen stops moving, or after four tries if it never does.
snap() {
  local last='' now
  for _ in 1 2 3 4; do
    xcrun simctl io "$SIMULATOR" screenshot "$1" >/dev/null
    now=$(cksum < "$1")
    [ "$now" != "$last" ] || break
    last=$now
    sleep 1
  done
  sips --resampleWidth 600 "$1" >/dev/null
}

show() {
  local pr sha folder branch remote file name label url mark id saved='' note
  pr=$(jq -er .pull_request.number "$GITHUB_EVENT_PATH")
  sha=$(jq -er .pull_request.head.sha "$GITHUB_EVENT_PATH")
  mark='<!-- app pictures -->' note='<!-- older -->'
  id=$(gh api --paginate "repos/$GITHUB_REPOSITORY/issues/$pr/comments" \
    --jq ".[] | select(.user.login == \"github-actions[bot]\" and (.body | startswith(\"$mark\"))) | .id" | sed -n 1p)

  if ! compgen -G 'pictures/*.png' >/dev/null; then
    [ -n "$id" ] || return 0
    gh api "repos/$GITHUB_REPOSITORY/issues/comments/$id" --jq .body | awk -v note="$note" -v sha="${sha:0:7}" '
      index($0, note) == 1 { next }
      { print }
      /^### / && !done { done = 1; print ""; print note "<b>These are from an older version.</b> The newest one (" sha ") has no pictures, because its build or the app stopped early." }' > comment.md
    gh api -X PATCH "repos/$GITHUB_REPOSITORY/issues/comments/$id" -F body=@comment.md --silent
    return 0
  fi

  folder=pr-$pr
  branch=$(mktemp -d)
  remote=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY.git
  gh auth setup-git
  git config --global user.name "github-actions[bot]"
  git config --global user.email "41898282+github-actions[bot]@users.noreply.github.com"

  # Never forced: if another pull request saved its pictures in between, start again from there.
  for _ in 1 2 3; do
    rm -rf "$branch"
    git clone -q --depth 1 --branch screenshots "$remote" "$branch" 2>/dev/null || git init -q -b screenshots "$branch"
    rm -rf "${branch:?}/$folder"
    mkdir -p "$branch/$folder" "$branch/web"
    for file in pictures/*.png; do
      [[ ${file##*/} =~ ^[a-z0-9-]+\.png$ ]] && cp "$file" "$branch/$folder/"
    done
    echo "Pictures of the app for its pull requests, made by .github/screenshots.sh. Safe to delete." > "$branch/README.md"
    # Vercel builds every branch it sees (Amigos' site is in web/). There is nothing to build here.
    echo '{ "git": { "deploymentEnabled": false } }' | tee "$branch/vercel.json" > "$branch/web/vercel.json"
    git -C "$branch" add -A
    git -C "$branch" commit -q --allow-empty -m "Pictures for pull request $pr"
    git -C "$branch" push -q "$remote" HEAD:screenshots && saved=yes && break
    sleep 3
  done
  [ -n "$saved" ] || { echo "::error::Couldn't save the pictures."; exit 1; }

  # Linked by commit, so the comment never shows an older copy from a cache.
  url=$GITHUB_SERVER_URL/$GITHUB_REPOSITORY/blob/$(git -C "$branch" rev-parse HEAD)/$folder
  {
    echo "$mark"
    echo "### How the app looks with this change"
    echo
    echo "Light on the left, dark on the right. A single picture means it looks the same in both. Tap one to see it bigger."
    for file in "$branch/$folder"/*-light.png; do
      name=$(basename "$file" -light.png)
      label=$(sed 's/^[0-9]*-//; s/-/ /g' <<< "$name")
      echo
      echo "**$label**"
      echo
      echo -n "<img alt=\"$label\" width=\"48%\" src=\"$url/$name-light.png?raw=true\">"
      cmp -s "$file" "${file%-light.png}-dark.png" ||
        echo -n " <img alt=\"$label, dark\" width=\"48%\" src=\"$url/$name-dark.png?raw=true\">"
      echo
    done
    echo
    echo "From version ${sha:0:7}."
    echo
    echo "_Pictures from this pull request's own build._"
  } > comment.md
  if [ -n "$id" ]; then
    gh api -X PATCH "repos/$GITHUB_REPOSITORY/issues/comments/$id" -F body=@comment.md --silent
  else
    gh api "repos/$GITHUB_REPOSITORY/issues/$pr/comments" -F body=@comment.md --silent
  fi
}

case $1 in
  take | show) "$@" ;;
  *) echo "Use: screenshots.sh take <build folder> [screen ...] | show" >&2; exit 2 ;;
esac
