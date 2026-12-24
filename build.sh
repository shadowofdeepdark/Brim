#!/bin/zsh
# ./build.sh          编译到 dist/
# ./build.sh install  编译并安装到「应用程序」，然后启动
set -e
cd "${0:A:h}"
[[ $(uname -m) == arm64 ]] || { echo "只支持 Apple 芯片的 Mac。Apple silicon only."; exit 1; }
xcrun --find swiftc >/dev/null 2>&1 || { echo "先安装苹果的命令行工具，再运行一次：xcode-select --install"; echo "Install Apple's command line tools first, then run this again: xcode-select --install"; exit 1; }
NAME=Brim   # 改名只改这里
APP="dist/$NAME.app"; C="$APP/Contents"; TMP=$(mktemp -d)
rm -rf dist; mkdir -p "$C/MacOS" "$C/Resources"
swiftc -swift-version 5 -O -whole-module-optimization -target arm64-apple-macos14.0 -module-name Xiaodao Sources/*.swift -o "$C/MacOS/Xiaodao" & J1=$!
clang -dynamiclib -fobjc-arc -Os -arch arm64 -arch arm64e -framework Foundation Bridge/MediaBridge.m -o "$C/Resources/MediaBridge.dylib" & J2=$!
cp Bridge/bridge.pl Resources/claude-hook.sh "$C/Resources/"; sed "s/APPNAME/$NAME/g" Resources/Info.plist > "$C/Info.plist"
cp -R Resources/en.lproj Resources/zh-Hans.lproj "$C/Resources/"
python3 tools/make_templates.py "$C/Resources/Templates"
# 图标只在第一次生成，之后复用
if [[ ! -f Resources/AppIcon.icns ]]; then
  mkdir "$TMP/AppIcon.iconset"; swift tools/make_icon.swift "$TMP/AppIcon.iconset"
  iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
fi
rm -rf "$TMP"; cp Resources/AppIcon.icns "$C/Resources/"
wait $J1; wait $J2
codesign -f -s - "$C/Resources/MediaBridge.dylib"
# 没有开发者证书，用固定标识签名，这样重新编译后不用再次授权
codesign -f -s - -r='designated => identifier "local.xiaodao.app"' "$APP"
echo "已生成 / Built: $PWD/$APP"
if [[ "$1" == install ]]; then
  D="/Applications/$NAME.app"
  # 同名但不是这个软件的，不碰
  if [[ -e "$D" && "$(defaults read "$D/Contents/Info" CFBundleIdentifier 2>/dev/null)" != local.xiaodao.app ]]; then
    echo "「应用程序」里已经有另一个 $NAME，没有覆盖。Another app named $NAME is already in Applications; nothing was replaced."; exit 1
  fi
  pkill -x Xiaodao || true; sleep 0.5
  rm -rf "$D"; ditto "$APP" "$D"; open "$D"; echo "已安装并打开 / Installed and opened: $D"
fi
