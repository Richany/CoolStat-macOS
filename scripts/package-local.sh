#!/bin/zsh
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "${project_root}"

# A new build must never remove an existing app or a user-supplied path.
app_output_path="${FANBAR_APP_OUTPUT:-${project_root}/dist/CoolStat.app}"
if [[ "${app_output_path}" != /* ]]; then
    app_output_path="${project_root}/${app_output_path}"
fi
if [[ "${app_output_path}" != *.app || -e "${app_output_path}" || -L "${app_output_path}" ]]; then
    print -u2 "Choose an unused .app path for FANBAR_APP_OUTPUT."
    exit 2
fi

# Resolve signing identity dynamically from Keychain when FANBAR_SIGN_IDENTITY is unset.
# Never hardcode personal emails, team IDs, or certificate fingerprints in the repo.
sign_identity="${FANBAR_SIGN_IDENTITY:-}"
if [[ -z "${sign_identity}" ]]; then
    sign_identity="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' '/"Apple Development:/ { print $2; exit }')"
fi
if [[ -z "${sign_identity}" ]]; then
    sign_identity="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' '/"Developer ID Application:/ { print $2; exit }')"
fi
if [[ -z "${sign_identity}" ]]; then
    print -u2 "No valid code-signing identity found. Set FANBAR_SIGN_IDENTITY or install an Apple Development certificate."
    exit 2
fi

print "Signing with certificate identity type: ${sign_identity%%:*}"

build_arguments=(-c release -Xlinker -headerpad_max_install_names)
if [[ "${FANBAR_DISABLE_SWIFTPM_SANDBOX:-0}" == "1" ]]; then
    build_arguments+=(--disable-sandbox)
fi
if [[ -n "${FANBAR_ARCHS:-}" ]]; then
    for architecture in ${(z)FANBAR_ARCHS}; do
        build_arguments+=(--arch "${architecture}")
    done
fi

swift build "${build_arguments[@]}"
binary_path="$(swift build "${build_arguments[@]}" --show-bin-path)"

# Ensure the app never traps on SwiftPM's single-arch Bundle.module accessor.
if strings -a "${binary_path}/FanBar" | grep -qE "could not load resource bundle|unable to find bundle named"; then
    print -u2 "FanBar links SwiftPM's trapping Bundle.module accessor; use FanBarResources instead."
    exit 1
fi

# Align bundle LSMinimumSystemVersion with the actual built binary minos (e.g. macOS 12 with Xcode 27).
detected_minos="$(xcrun vtool -show-build "${binary_path}/FanBar" | awk '$1 == "minos" { print $2; exit }')"
if [[ -z "${detected_minos}" ]]; then
    print -u2 "Could not determine deployment target of FanBar binary."
    exit 1
fi
print "Detected binary minimum macOS version: ${detected_minos}"

app_id="local.ric.coolstat.app"
helper_id="local.ric.coolstat.helper"
cli_id="local.ric.coolstat.cli"
diagnostics_id="local.ric.coolstat.diagnostics"

stage_dir="$(mktemp -d "${TMPDIR:-/tmp}/coolstat-stage.XXXXXX")"
trap 'rm -rf "${stage_dir}"' EXIT

bundle_path="${stage_dir}/CoolStat.app"
mkdir -p \
    "${bundle_path}/Contents/MacOS" \
    "${bundle_path}/Contents/Helpers" \
    "${bundle_path}/Contents/Frameworks" \
    "${bundle_path}/Contents/Resources" \
    "${bundle_path}/Contents/Library/LaunchServices" \
    "${bundle_path}/Contents/Library/LaunchDaemons"

cp "App/Info.plist" "${bundle_path}/Contents/Info.plist"
plutil -insert CoolStatLocalBuild -bool true "${bundle_path}/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "CoolStat" "${bundle_path}/Contents/Info.plist"
plutil -replace CFBundleName -string "CoolStat" "${bundle_path}/Contents/Info.plist"
plutil -replace CFBundleIconFile -string "CoolStat.icns" "${bundle_path}/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :LSMinimumSystemVersion ${detected_minos}" "${bundle_path}/Contents/Info.plist"

cp "${binary_path}/FanBar" "${bundle_path}/Contents/MacOS/FanBar"
cp "${binary_path}/FanBarDiagnostics" "${bundle_path}/Contents/MacOS/FanBarDiagnostics"
cp "${binary_path}/FanBarCLI" "${bundle_path}/Contents/Helpers/fanbar"
cp "${binary_path}/FanBarHelper" "${bundle_path}/Contents/Library/LaunchServices/${helper_id}"
chmod 755 \
    "${bundle_path}/Contents/MacOS/FanBar" \
    "${bundle_path}/Contents/MacOS/FanBarDiagnostics" \
    "${bundle_path}/Contents/Helpers/fanbar" \
    "${bundle_path}/Contents/Library/LaunchServices/${helper_id}"

sparkle_source=""
if [[ -d "${binary_path}/Sparkle.framework" ]]; then
    sparkle_source="${binary_path}/Sparkle.framework"
elif [[ -d "${project_root}/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" ]]; then
    sparkle_source="${project_root}/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
fi
if [[ -z "${sparkle_source}" ]]; then
    print -u2 "Could not locate Sparkle.framework."
    exit 1
fi
ditto "${sparkle_source}" "${bundle_path}/Contents/Frameworks/Sparkle.framework"

# Ensure executables resolve @rpath/Sparkle.framework from Contents/Frameworks.
for executable in "${bundle_path}/Contents/MacOS/FanBar" "${bundle_path}/Contents/MacOS/FanBarDiagnostics"; do
    if ! otool -l "${executable}" | grep -q "@executable_path/../Frameworks"; then
        install_name_tool -add_rpath "@executable_path/../Frameworks" "${executable}"
    fi
done

# Copy resources, icons, helper launchd plist, and notices.
if [[ -d "${binary_path}/FanBar_FanBar.bundle" ]]; then
    ditto "${binary_path}/FanBar_FanBar.bundle" "${bundle_path}/Contents/Resources/FanBar_FanBar.bundle"
fi
swift scripts/monitor-icon.swift "${stage_dir}/CoolStat.iconset"
iconutil --convert icns -o "${bundle_path}/Contents/Resources/CoolStat.icns" "${stage_dir}/CoolStat.iconset"
cp "App/${helper_id}.plist" "${bundle_path}/Contents/Library/LaunchDaemons/${helper_id}.plist"
cp "THIRD_PARTY_NOTICES.md" "${bundle_path}/Contents/Resources/THIRD_PARTY_NOTICES.md"
cp "ThirdParty/Sparkle-LICENSE.txt" "${bundle_path}/Contents/Resources/Sparkle-LICENSE.txt"
cp LICENSE "${bundle_path}/Contents/Resources/LICENSE"

# Minimal local entitlements without upstream's hardcoded App Group (which fails AMFI without a matching profile).
local_entitlements="${stage_dir}/local.entitlements"
cat > "${local_entitlements}" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
</dict>
</plist>
EOF

sign_arguments=(--force --options runtime)
if [[ "${sign_identity}" == Developer\ ID\ Application:* ]]; then
    sign_arguments+=(--timestamp)
fi

sparkle_framework="${bundle_path}/Contents/Frameworks/Sparkle.framework/Versions/B"
for signable in \
    "${sparkle_framework}/XPCServices/Downloader.xpc" \
    "${sparkle_framework}/XPCServices/Installer.xpc" \
    "${sparkle_framework}/Updater.app" \
    "${sparkle_framework}/Autoupdate" \
    "${bundle_path}/Contents/Frameworks/Sparkle.framework"; do
    codesign "${sign_arguments[@]}" \
        --preserve-metadata=identifier,entitlements,flags \
        --sign "${sign_identity}" "${signable}"
done

codesign "${sign_arguments[@]}" --identifier "${diagnostics_id}" \
    --sign "${sign_identity}" "${bundle_path}/Contents/MacOS/FanBarDiagnostics"
codesign "${sign_arguments[@]}" --identifier "${cli_id}" \
    --sign "${sign_identity}" "${bundle_path}/Contents/Helpers/fanbar"
codesign "${sign_arguments[@]}" --identifier "${helper_id}" \
    --sign "${sign_identity}" "${bundle_path}/Contents/Library/LaunchServices/${helper_id}"
codesign "${sign_arguments[@]}" \
    --entitlements "${local_entitlements}" \
    --identifier "${app_id}" \
    --sign "${sign_identity}" "${bundle_path}"

codesign --verify --deep --strict --verbose=2 "${bundle_path}"

mkdir -p "${app_output_path:h}"
# Reserve the destination atomically, even if two local builds finish together.
mkdir "${app_output_path}"
mv "${bundle_path}/Contents" "${app_output_path}/Contents"
codesign --verify --deep --strict "${app_output_path}"
print "Built ${app_output_path}"
