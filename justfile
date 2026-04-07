set shell := ["bash", "-eu", "-o", "pipefail", "-c"]
set dotenv-load := true
set positional-arguments := true

app_name := "Macover"
version := env("VERSION", "1.0.0")
build_dir := "build"
app_bundle := build_dir + "/" + app_name + ".app"
dmg_root := build_dir + "/dmg"
dmg_name := app_name + "-" + version + ".dmg"
dmg_path := build_dir + "/" + dmg_name
zip_name := app_name + "-" + version + ".zip"
zip_path := build_dir + "/" + zip_name
vol_name := app_name

default: lint fmt build

check: lint fmt

fmt:
    @echo "Formatting code..."
    swiftformat .
    shellcheck build.sh
    oxfmt . --write
    just --fmt --unstable

lint:
    @echo "Linting code..."
    swiftlint .
    oxlint . --fix-dangerously --max-warnings=0

build:
    @echo "Building project..."
    /bin/bash ./build.sh

dmg: build
    @echo "Packaging DMG..."
    rm -rf "{{ dmg_root }}" "{{ dmg_path }}"
    mkdir -p "{{ dmg_root }}"
    cp -R "{{ app_bundle }}" "{{ dmg_root }}/"
    ln -s /Applications "{{ dmg_root }}/Applications"
    hdiutil create -volname "{{ vol_name }}" -srcfolder "{{ dmg_root }}" -ov -format UDZO "{{ dmg_path }}"

zip: build
    @echo "Packaging ZIP..."
    rm -f "{{ zip_path }}"
    ditto -c -k --sequesterRsrc --keepParent "{{ app_bundle }}" "{{ zip_path }}"

release: dmg zip
    @echo "Release artifacts ready at {{ dmg_path }} and {{ zip_path }}"
