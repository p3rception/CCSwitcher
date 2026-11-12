#!/bin/zsh
# Brings the custom branch up to the newest stable upstream release, tests it
# and installs it over /Applications/CCSwitcher.app. Sparkle is off in this
# fork, so an upstream release can't replace the custom build.
#
# A merge conflict stops the script. Resolve it, run `git commit`, then run the
# script again: the build compares its stamped commit with HEAD, so a merged
# but uninstalled release is still built.

set -euo pipefail
cd "${0:A:h}/.."

branch=custom
app=/Applications/CCSwitcher.app
built=build/Build/Products/Release/CCSwitcher.app
# The active developer dir is the Command Line Tools, which have no xcodebuild.
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

[[ "$(git branch --show-current)" == "$branch" ]] || { echo "Switch to the $branch branch first." >&2; exit 1; }
[[ -z "$(git status --porcelain)" ]] || { echo "Commit or stash your changes first." >&2; exit 1; }

git fetch --tags upstream
tag="$(git tag -l 'v*' --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | head -1)"

if ! git merge-base --is-ancestor "$tag" HEAD; then
    git merge --no-edit -m "Merge upstream $tag" "$tag" || {
        echo "Resolve the conflicts, run 'git commit', then run this script again." >&2
        exit 1
    }
fi

commit="$(git rev-parse --short HEAD)"
installed="$(/usr/libexec/PlistBuddy -c 'Print :CCSwitcherBuildCommit' "$app/Contents/Info.plist" 2>/dev/null || true)"
if [[ "$installed" == "$commit" ]]; then
    echo "Up to date: $tag is merged and installed."
    exit 0
fi

xcodegen generate
xcodebuild -project CCSwitcher.xcodeproj -scheme CCSwitcher -destination 'platform=macOS' \
    -derivedDataPath build CODE_SIGNING_ALLOWED=NO test
# Ad hoc signed: the fork has no Apple team. Upstream's DEVELOPMENT_TEAM is
# blanked so Xcode doesn't look for its certificates.
xcodebuild -project CCSwitcher.xcodeproj -scheme CCSwitcher -configuration Release \
    -derivedDataPath build CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build

plutil -replace CCSwitcherBuildCommit -string "$commit" "$built/Contents/Info.plist"
codesign --force --sign - --preserve-metadata=identifier,entitlements,flags "$built"

if pgrep -xq CCSwitcher; then
    osascript -e 'quit app "CCSwitcher"'
    while pgrep -xq CCSwitcher; do sleep 0.5; done
fi
rm -rf /Applications/CCSwitcher.app
ditto "$built" "$app"
open "$app"
echo "Installed $tag at $commit."
