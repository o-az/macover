set shell := ["bash", "-eu", "-o", "pipefail", "-c"]
set dotenv-load := true
set positional-arguments := true

app_name := "Macover"
build_dir := "build"
app_bundle := build_dir + "/" + app_name + ".app"
dmg_root := build_dir + "/dmg"
dmg_name := app_name + ".dmg"
dmg_path := build_dir + "/" + dmg_name
vol_name := app_name

default: lint fmt build

check: lint fmt

fmt:
    @echo "Formatting code..."
    swiftformat .
    shellcheck build.sh
    just --fmt --unstable

lint:
    @echo "Linting code..."
    swiftlint .

build:
    @echo "Building project..."
    /bin/bash ./build.sh

sign-app: build
    @echo "Signing app bundle..."
    test -n "$APPLE_DEVELOPER_ID"; or begin; echo "Set APPLE_DEVELOPER_ID to your Developer ID Application certificate name."; exit 1; end
    codesign --force --deep --options runtime --sign "$APPLE_DEVELOPER_ID" "{{ app_bundle }}"

dmg: build
    @echo "Packaging DMG..."
    rm -rf "{{ dmg_root }}" "{{ dmg_path }}"
    mkdir -p "{{ dmg_root }}"
    cp -R "{{ app_bundle }}" "{{ dmg_root }}/"
    ln -s /Applications "{{ dmg_root }}/Applications"
    hdiutil create -volname "{{ vol_name }}" -srcfolder "{{ dmg_root }}" -ov -format UDZO "{{ dmg_path }}"

notarize-dmg: dmg
    @echo "Submitting DMG for notarization..."
    test -n "$APPLE_NOTARY_PROFILE"; or begin; echo "Set APPLE_NOTARY_PROFILE to an xcrun notarytool keychain profile."; exit 1; end
    xcrun notarytool submit "{{ dmg_path }}" --keychain-profile "$APPLE_NOTARY_PROFILE" --wait

staple-dmg:
    @echo "Stapling notarization ticket..."
    xcrun stapler staple "{{ dmg_path }}"

release: sign-app dmg notarize-dmg staple-dmg
    @echo "Release DMG ready at {{ dmg_path }}"
