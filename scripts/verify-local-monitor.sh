#!/bin/zsh
# Static package checks only. Never launch or register a helper.
set -euo pipefail
app="${1:?Pass the local .app path}"
contents="$app/Contents"
info="$contents/Info.plist"
helper_id="local.ric.coolstat.helper"
helper="$contents/Library/LaunchServices/$helper_id"
job="$contents/Library/LaunchDaemons/$helper_id.plist"
codesign --verify --deep --strict "$app"
codesign --verify --strict "$helper"
team="$(codesign -dv "$helper" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
[[ -n "$team" && "$team" != 'not set' ]]
codesign --verify --strict -R="anchor apple generic and identifier \"local.ric.coolstat.app\" and certificate leaf[subject.OU] = \"$team\"" "$app"
codesign --verify --strict -R="anchor apple generic and identifier \"$helper_id\" and certificate leaf[subject.OU] = \"$team\"" "$helper"
[[ -x "$contents/Helpers/fanbar" && ! -e "$contents/Resources/Raycast" ]]
[[ ! -e "$contents/PlugIns/FanBarWidget.appex" && ! -e "$contents/Resources/AppIcons" ]]
for resource in CoolStat.icns LICENSE THIRD_PARTY_NOTICES.md Sparkle-LICENSE.txt FanBar_FanBar.bundle; do
    [[ -e "$contents/Resources/$resource" ]] || { print -u2 "Missing $resource"; exit 1; }
done
/usr/bin/python3 -I -B - "$info" "$job" <<'PY'
import plistlib
import sys
with open(sys.argv[1], "rb") as stream:
    info = plistlib.load(stream)
with open(sys.argv[2], "rb") as stream:
    job = plistlib.load(stream)
assert info["CoolStatLocalBuild"] is True
assert info["CFBundleDisplayName"] == "CoolStat"
assert info["CFBundleIconFile"] == "CoolStat.icns"
assert "SUFeedURL" not in info and not info["SUEnableAutomaticChecks"]
assert info["CFBundleIdentifier"] == "local.ric.coolstat.app"
assert job["Label"] == "local.ric.coolstat.helper"
assert job["BundleProgram"] == "Contents/Library/LaunchServices/" + job["Label"]
assert job["MachServices"] == {job["Label"]: True}
assert job["AssociatedBundleIdentifiers"] == [info["CFBundleIdentifier"]]
print("Verified local package, signatures, service identity and resources. Minimum macOS", info["LSMinimumSystemVersion"])
PY
