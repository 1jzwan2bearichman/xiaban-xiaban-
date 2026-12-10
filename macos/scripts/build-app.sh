#!/bin/bash
# Build dist/Xiaban.app on a Mac. Does not install, does not open the app,
# does not change Gatekeeper, and does not request privacy permissions.
set -euo pipefail

if [[ "$(uname)" != "Darwin" ]]; then
  echo "请在 Mac 上构建。当前系统是 $(uname)。" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MACOS="$ROOT/macos"
DIST="$ROOT/dist"
APP="$DIST/Xiaban.app"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

ENGINE=(
  "$MACOS/Sources/Engine/Model.swift"
  "$MACOS/Sources/Engine/WorkMath.swift"
  "$MACOS/Sources/Engine/StageEngine.swift"
  "$MACOS/Sources/Engine/CopyCatalog.swift"
)
APP_SOURCES=(
  "${ENGINE[@]}"
  "$MACOS/Sources/App/Store.swift"
  "$MACOS/Sources/App/LoginItem.swift"
  "$MACOS/Sources/App/Session.swift"
  "$MACOS/Sources/App/BlobArtist.swift"
  "$MACOS/Sources/App/WidgetView.swift"
  "$MACOS/Sources/App/StatusItemController.swift"
  "$MACOS/Sources/App/SettingsWindow.swift"
  "$MACOS/Sources/App/main.swift"
)

echo "运行工时规则测试…"
TEST_BIN="$(mktemp -t xiaban-tests)"
swiftc \
  -target "$(uname -m)-apple-macosx13.0" \
  -sdk "$SDK" \
  -O \
  -o "$TEST_BIN" \
  "${ENGINE[@]}" \
  "$MACOS/Tests/RunCases.swift"
"$TEST_BIN" "$ROOT/copy/copy.json"
rm -f "$TEST_BIN"

compile_one() {
  local arch="$1"
  local out="$2"
  set +e
  swiftc \
    -target "${arch}-apple-macosx13.0" \
    -sdk "$SDK" \
    -O \
    -whole-module-optimization \
    -framework AppKit \
    -framework ServiceManagement \
    -o "$out" \
    "${APP_SOURCES[@]}"
  local status=$?
  set -e
  return "$status"
}

TMP="$(mktemp -d)"
HOST="$(uname -m)"
BINARIES=()
for arch in "$HOST" arm64 x86_64; do
  skip=0
  for seen in "${BINARIES[@]+"${BINARIES[@]}"}"; do
    if [[ "$seen" == "$arch" ]]; then
      skip=1
    fi
  done
  if [[ "$skip" -eq 1 ]]; then
    continue
  fi
  if compile_one "$arch" "$TMP/Xiaban-$arch"; then
    BINARIES+=("$arch")
  else
    if [[ "$arch" == "$HOST" ]]; then
      echo "当前架构 $arch 编译失败。" >&2
      exit 1
    fi
    echo "跳过 $arch（这台 Mac 的 SDK 编不了这个架构）。"
  fi
done

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
if [[ "${#BINARIES[@]}" -gt 1 ]]; then
  lipo -create "${BINARIES[@]/#/$TMP/Xiaban-}" -output "$APP/Contents/MacOS/Xiaban"
else
  cp "$TMP/Xiaban-${BINARIES[0]}" "$APP/Contents/MacOS/Xiaban"
fi
rm -rf "$TMP"

cp "$MACOS/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/copy/copy.json" "$APP/Contents/Resources/copy.json"
cp "$MACOS/Resources/ICONS.md" "$APP/Contents/Resources/ICONS.md"
if [[ -f "$MACOS/Resources/AppIcon.icns" ]]; then
  cp "$MACOS/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi
if [[ -f "$MACOS/Resources/MenuBarIcon.png" ]]; then
  cp "$MACOS/Resources/MenuBarIcon.png" "$APP/Contents/Resources/MenuBarIcon.png"
fi
if [[ -f "$MACOS/Resources/MenuBarIcon.pdf" ]]; then
  cp "$MACOS/Resources/MenuBarIcon.pdf" "$APP/Contents/Resources/MenuBarIcon.pdf"
fi

# Ad-hoc signature so a locally built app can open. This does not disable Gatekeeper.
codesign --force --sign - --identifier "com.xiaban.xiaban" "$APP"

echo
echo "构建完成：$APP"
echo "没有安装到「应用程序」，也没有启动。在 Finder 里打开 dist/Xiaban.app 即可。"
echo "不需要关闭 Gatekeeper。"
