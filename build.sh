#!/bin/zsh
# Builds HQ and installs it to /Applications/HQ.app, where Spotlight finds it.
# Build products live in ~/Library/Developer/HQ, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
#        ./build.sh --dev      install the test copy only (tools/*.sh use it); combine with --debug
#        ./build.sh --force "why"   install a tree tools/check.sh --release hasn't passed, and say why
set -euo pipefail
here=${0:A:h}
name="HQ"
# HQ_RUN=name, or HQ_BUILD_DIR and HQ_DEV_APP: a build folder and a test copy of your own, to build beside another run.
source "$here/tools/lib.zsh"
scratch="${HQ_BUILD_DIR:-$HOME/Library/Developer/$name/build}"
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# Sign with your Apple Development certificate when you have one (Xcode >
# Settings > Accounts). Otherwise sign ad hoc, which is fine for your own Mac.
identity="${SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

# A test copy's build waits while tools/check.sh runs: a new copy mid-run would mix two builds in one result, and a
# build beside it slows the gate (tools/lock.zsh).
if [[ " $* " == *" --dev "* ]]; then
  test_lock shared "build.sh $*${HQ_DEV_APP:+ HQ_DEV_APP=${HQ_DEV_APP/#$HOME/~}}"
fi
# Your HQ gets only a tree the release gate passed (its stamp); --force "why" installs another, out loud.
if [[ " $* " != *" --dev "* ]]; then
  if [[ " $* " == *" --force "* ]]; then
    why=${@[$(( ${@[(i)--force]} + 1 ))]:-}
    [[ -n "$why" && "$why" != --* ]] || { echo "--force needs a reason: ./build.sh --force \"why\""; exit 1; }
    echo "installing without the release gate: $why"
  elif ! "$here/tools/stamp.sh" verify; then
    echo "install refused: tools/check.sh --release hasn't passed for this tree; or ./build.sh --force \"why\""
    exit 1
  fi
fi
build=(swift build -c $config --package-path "$here")
# A test copy's build yields the CPU to your apps (nice 10): as fast on a free machine (T-1037).
[[ " $* " == *" --dev "* ]] && build=(nice -n 10 $build)
# The release test copy compiles file by file, in parallel: 60 s cold against 180 s for one whole module. Your HQ keeps
# the whole-module build. SwiftPM passes no -incremental in release, so a one-line edit recompiled every file (30 s):
# with it, 5 s (T-1037). Only SwiftPM's native build system builds file by file, and it warns it's deprecated: that one
# warning is left out.
if [[ " $* " == *" --dev "* && $config == release ]]; then
  scratch="${HQ_BUILD_DIR:-$HOME/Library/Developer/$name/gate-build}"
  build+=(--build-system native -Xswiftc -no-whole-module-optimization -Xswiftc -incremental)
fi
build+=(--scratch-path "$scratch")
# A cloned build folder: its module cache names the folder it was built in (Foundation's module records it), which the
# compiler refuses. It goes.
for cache in "$scratch"/*/{release,debug}/ModuleCache(N/); do
  pcm=("$cache"/*/Foundation-*.pcm(N[1]))
  if (( ${#pcm} )) && ! grep -qF "$cache/" "$pcm[1]"; then
    echo "the module cache was built in another folder: clearing it"
    rm -rf "$cache"
  fi
done
set +e
$build 2>&1 | grep -E "error|warning|Build complete" | grep -v -e "^\[" -e "--build-system native. has been deprecated" -e "ignoring -incremental"
codes=($pipestatus)
set -e
# A failed build fails, though an older binary is still there (a cloned build folder).
(( codes[1] == 0 )) || { echo "build failed: swift build exited ${codes[1]}"; exit 1; }
bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile: a second build shows its errors. With none,
# the newer files only had their dates bumped (a checkout, a merge) and SwiftPM had nothing to relink.
stale=$(find "$here/Sources" "$here/HQKit/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  errors=$($build 2>&1 | sed $'s/\e\\[[0-9;]*m//g' | grep -E "error:" | head -20 || true)
  if [[ -n "$errors" ]]; then
    echo "build failed: binary is older than $stale"
    print -r -- "$errors"
    exit 1
  fi
  touch "$bin"
fi

# --dev installs a copy for tests (~/Library/Developer/HQ/HQ.app), leaving the user's /Applications/HQ.app and the hq link alone.
dev=0
[[ " $* " == *" --dev "* ]] && dev=1
if (( dev )); then app="${HQ_DEV_APP:-$HOME/Library/Developer/$name/$name.app}"; else app="/Applications/$name.app"; fi
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
# The version: RELEASE_NOTES.md's top entry (`## v17 · 2026-11-20 · …` is 17). The test copy says -dev; an install
# says -unreleased unless that entry is dated, the tree is committed and the gate wasn't forced.
top=$(grep -m1 '^## v' "$here/RELEASE_NOTES.md" || true)
version=${${top#\#\# v}%% *}
[[ -n "$version" ]] || version=0
if (( dev )); then
  version+="-dev"
elif [[ " $* " == *" --force "* || ! "$top" =~ ' · [0-9]{4}-[0-9]{2}-[0-9]{2}' ]] \
  || [[ -n "$(git -C "$here" status --porcelain)" ]]; then
  version+="-unreleased"
fi
# A test copy has its own bundle id: a launch by id (a banner click, a reopen) never picks it for the user's HQ.
bundle_id=io.github.co42.hq
(( dev )) && bundle_id+=.dev
build=$(date +%Y%m%d%H%M)
sed -e "s/__BUILD__/$build/" -e "s/__VERSION__/$version/" -e "s/__BUNDLE_ID__/$bundle_id/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
# The icon and the accent: Icon/ -> Resources/Assets.car + AppIcon.icns, compiled when Icon/'s content changed (its hash in
# Resources/AppIcon.hash). A fresh worktree, which has no Resources/, takes them from the main checkout when its Icon/ is the same.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  icon_hash() { (cd "$1" && find Icon -type f ! -name .DS_Store -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d' ' -f1) }
  # Whether checkout $1 holds the icon for Icon/ as it is: its hash, or one compiled before the hash was kept and newer than Icon/.
  icon_current() {
    [[ -f "$1/Resources/Assets.car" && -f "$1/Resources/AppIcon.icns" ]] || return 1
    if [[ -f "$1/Resources/AppIcon.hash" ]]; then [[ "$(<"$1/Resources/AppIcon.hash")" == "$(icon_hash "$1")" ]]
    else [[ -z "$(find "$1/Icon" -newer "$1/Resources/Assets.car" | head -1)" ]]; fi
  }
  hash=$(icon_hash "$here")
  main=$(git -C "$here" worktree list --porcelain | sed -n '1s/^worktree //p')
  if icon_current "$here"; then
    print -r -- "$hash" >| "$here/Resources/AppIcon.hash"
  elif [[ -n "$main" && "$main" != "$here" ]] && icon_current "$main" && [[ "$(icon_hash "$main")" == "$hash" ]]; then
    mkdir -p "$here/Resources"
    cp -c "$main/Resources/Assets.car" "$main/Resources/AppIcon.icns" "$here/Resources/"
    print -r -- "$hash" >| "$here/Resources/AppIcon.hash"
  elif "$here/tools/make_icon.sh"; then
    print -r -- "$hash" >| "$here/Resources/AppIcon.hash"
  else
    echo "warning: the icon did not compile (tools/make_icon.sh); installing without it"
  fi
  [[ -f "$car" ]] && cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
# mermaid.js (Vendor/mermaid, MIT) draws diagrams in markdown.
cp -R "$here/Vendor/mermaid" "$app/Contents/Resources/Mermaid"
# The Claude Code plugin and its installer, so Setup › Install works from the app alone.
mkdir -p "$app/Contents/Resources/Plugin"
cp -R "$here/.claude-plugin" "$here/plugin" "$app/Contents/Resources/Plugin/"
cp "$here/tools/install-plugin.sh" "$app/Contents/Resources/Plugin/install.sh"
# The plugin has the app's version (an unreleased install adds its build: Claude Code caches a plugin per version).
plugin_json="$app/Contents/Resources/Plugin/plugin/.claude-plugin/plugin.json"
bundled=$version
[[ $version == *-unreleased ]] && bundled+=".$build"
jq --arg v "$bundled" '.version = $v' "$plugin_json" > "$plugin_json.tmp" && mv "$plugin_json.tmp" "$plugin_json"
xattr -cr "$app"
codesign --force --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "installed $app (signed: ${identity})"
# LaunchServices reads the new bundle id now, not at its next scan.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$app" 2>/dev/null || true
(( dev )) && exit 0
# A new bundle at the same path: Spotlight reindexes it.
mdimport "$app" >/dev/null 2>&1 || true
# The CLI: the app binary under a short name on PATH (bama agent-cli skill).
mkdir -p "$HOME/.local/bin"
ln -sf "$app/Contents/MacOS/$name" "$HOME/.local/bin/hq"

# Claude Code runs the plugin from a copy per version: new sessions get this one once it is installed.
installed=$(jq -r '.plugins["hq@hq"][0].version // empty' ~/.claude/plugins/installed_plugins.json 2>/dev/null || true)
if [[ $installed != "$bundled" ]]; then
  echo "hq plugin ${installed:-none} installed, $bundled bundled: updating it"
  "$app/Contents/Resources/Plugin/install.sh" "$app/Contents/Resources/Plugin" >/dev/null || echo "the plugin update failed: run tools/install-plugin.sh"
elif ! diff -rq "$app/Contents/Resources/Plugin/plugin" ~/.claude/plugins/cache/hq/hq/$installed >/dev/null 2>&1; then
  # The same version with other files (more work went into it): an update sees nothing new, a reinstall takes them.
  echo "hq plugin $bundled changed since it was installed: reinstalling it"
  claude=$(command -v claude || echo "$HOME/.local/bin/claude")
  { "$claude" plugin uninstall hq@hq && "$app/Contents/Resources/Plugin/install.sh" "$app/Contents/Resources/Plugin"; } >/dev/null \
    || echo "the plugin reinstall failed: run tools/install-plugin.sh"
fi

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
