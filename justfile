set shell := ["bash", "-eu", "-o", "pipefail", "-c"]
set dotenv-load := true
set positional-arguments := true

app_name := "Macover"
vol_name := app_name
build_dir := "build"
dmg_root := build_dir + "/dmg"
app_bundle := build_dir + "/" + app_name + ".app"
oxfmt_args := if env("CI", "") == "true" { ". --check" } else { ". --write" }
oxlint_args := if env("CI", "") == "true" { ". --max-warnings=0 --format=github" } else { ". --fix-dangerously" }

default: lint fmt build

check: lint fmt

fmt:
    @echo "Formatting code..."
    swiftformat .
    shfmt --write .
    oxfmt {{ oxfmt_args }}
    just --fmt --unstable

lint:
    @echo "Linting code..."
    swiftlint .
    shellcheck build.sh
    oxlint {{ oxlint_args }}

build:
    @echo "Building project..."
    /bin/bash ./build.sh

dmg: build
    @echo "Packaging DMG..."
    version="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)}"; dmg_path="{{ build_dir }}/{{ app_name }}-$${version}.dmg"; rm -rf "{{ dmg_root }}" "$$dmg_path"; mkdir -p "{{ dmg_root }}"; cp -R "{{ app_bundle }}" "{{ dmg_root }}/"; ln -s /Applications "{{ dmg_root }}/Applications"; hdiutil create -volname "{{ vol_name }}" -srcfolder "{{ dmg_root }}" -ov -format UDZO "$$dmg_path"

zip: build
    @echo "Packaging ZIP..."
    version="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)}"; zip_path="{{ build_dir }}/{{ app_name }}-$${version}.zip"; rm -f "$$zip_path"; ditto -c -k --sequesterRsrc --keepParent "{{ app_bundle }}" "$$zip_path"

package: dmg zip
    version="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)}"; \
    echo "Release artifacts ready at {{ build_dir }}/{{ app_name }}-$${version}.dmg and {{ build_dir }}/{{ app_name }}-$${version}.zip"

release:
    @echo "Creating release tag..."
    version="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)}"; \
    current_branch=$$(git branch --show-current); \
    [ "$$current_branch" = "main" ] || { echo "Switch to main before releasing. Current branch: $$current_branch"; exit 1; }; \
    git diff --quiet && git diff --cached --quiet || { echo "Working tree must be clean before releasing."; exit 1; }; \
    git fetch origin main --tags; \
    git pull --ff-only origin main; \
    tag="v$$version"; \
    git rev-parse "refs/tags/$$tag" >/dev/null 2>&1 && { echo "Tag $$tag already exists."; exit 1; } || true; \
    git tag "$$tag"; \
    git push origin "$$tag"; \
    echo "Pushed $$tag. GitHub Actions will build and publish the release."
