#!/bin/sh

set -eu

project_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
distribution_dir=${MACLOCK_DISTRIBUTION_DIR:-"$project_dir/dist"}
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$project_dir/Resources/Info.plist")

case "$version" in
  *-zh) ;;
  *)
    echo "Chinese release version must end with -zh; got '$version'." >&2
    exit 1
    ;;
esac

app_path="$project_dir/.build/MacLock.app"
dmg_path="$distribution_dir/MacLock-zh-$version.dmg"
checksum_path="$dmg_path.sha256"
stage_dir=$(mktemp -d "${TMPDIR:-/tmp}/maclock-zh.XXXXXX")

cleanup() {
  rm -rf "$stage_dir"
}
trap cleanup EXIT HUP INT TERM

MACLOCK_SIGNING_IDENTITY=- MACLOCK_UNIVERSAL=1 MACLOCK_PRIVATE_BUILD=0 \
  "$project_dir/scripts/build-app.sh"
codesign --verify --deep --strict --verbose=2 "$app_path"

architectures=$(lipo -archs "$app_path/Contents/MacOS/MacLock")
if [ "$architectures" != "x86_64 arm64" ] && [ "$architectures" != "arm64 x86_64" ]; then
  echo "Release binary must contain arm64 and x86_64; got '$architectures'." >&2
  exit 1
fi

mkdir -p "$distribution_dir" "$stage_dir/MacLock-zh"
ditto "$app_path" "$stage_dir/MacLock-zh/MacLock-zh.app"
ln -s /Applications "$stage_dir/MacLock-zh/Applications"
cp "$project_dir/docs/安装说明.txt" "$stage_dir/MacLock-zh/安装说明.txt"

rm -f "$dmg_path" "$checksum_path"
hdiutil create \
  -volname "MacLock 中文版" \
  -srcfolder "$stage_dir/MacLock-zh" \
  -format UDZO \
  -ov \
  "$dmg_path" >/dev/null

(cd "$distribution_dir" && shasum -a 256 "$(basename "$dmg_path")" > "$(basename "$checksum_path")")
printf '%s\n%s\n' "$dmg_path" "$checksum_path"
