#!/bin/bash
# 建置拾音：swift build → 組成 build/Shiyin.app → 簽章（自簽憑證、ad-hoc，或 Developer ID）。
# 用法：scripts/build-app.sh [--install | --debug]
#   SHIYIN_DEVELOPER_ID=1  用 Developer ID 簽（Hardened Runtime、時間戳、entitlements，design §112.2）；找不到身分就失敗。
#                          要連到 Apple 的時間戳伺服器，平常的本機建置不用開
#   --install  先結束執行中的拾音，再裝到 ~/Applications
#   --debug    建置 DEBUG 版（含驗證用控制通道，見 scripts/dev/shiyinctl.swift），不能和 --install 一起用
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Resources/Info.plist)"
# 建置暫存和 .app 都不放專案資料夾：桌面有 iCloud 同步，除了會上傳幾百 MB，
# iCloud 加在檔案上的延伸屬性也會讓 codesign 失敗。專案裡的 build 是指過去的捷徑。
# 好幾個工作同時建置時用 SHIYIN_SCRATCH 分開（例如 ~/Library/Caches/ShiyinBuild-<分支>），不會結束別人的測試版
SCRATCH="${SHIYIN_SCRATCH:-$HOME/Library/Caches/Shiyin-zh-Hans-Build}"
APP="$SCRATCH/app/Shiyin.app"
CONFIG="release"
[ "${1:-}" = "--debug" ] && CONFIG="debug"

# --disable-keychain：下載 whisper.cpp 的 XCFramework 時不要去鑰匙圈找 GitHub 帳密
swift build -c "$CONFIG" --arch arm64 --disable-keychain --scratch-path "$SCRATCH"
BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --disable-keychain --scratch-path "$SCRATCH" --show-bin-path)"

# 重建前先結束從這個路徑啟動的拾音：不然 LaunchServices 會把重建後的 bundle 當成另一個 app，
# 兩個程序共用同一個資料庫、同時跑工作。10 秒內沒結束（例如卡在結束確認）就強制結束：
# 錄音下次開啟會自動復原，工作會重新排隊。不影響 ~/Applications 裡安裝的那一份。
if pgrep -f "$APP/Contents/MacOS/Shiyin" >/dev/null; then
  pkill -TERM -f "$APP/Contents/MacOS/Shiyin" || true
  for _ in $(seq 1 20); do pgrep -f "$APP/Contents/MacOS/Shiyin" >/dev/null || break; sleep 0.5; done
  pkill -KILL -f "$APP/Contents/MacOS/Shiyin" || true
fi
rm -rf "$APP"
mkdir -p "$SCRATCH/app"
[ -L "$ROOT/build" ] || { rm -rf "$ROOT/build"; ln -s "$SCRATCH/app" "$ROOT/build"; }
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp "$BIN_DIR/Shiyin" "$APP/Contents/MacOS/Shiyin"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# 调试构建可以使用测试更新源，正式构建禁用应用内更新。
if [ "$CONFIG" = debug ] && [ -n "${SHIYIN_UPDATE_URL:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :ShiyinUpdateURL ${SHIYIN_UPDATE_URL}" "$APP/Contents/Info.plist"
fi
# 匿名使用統計的網址（design §30.6、R40）：SHIYIN_USAGE_URL=https://… 帶入；沒帶就是不送統計的版本
if [ -n "${SHIYIN_USAGE_URL:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :ShiyinUsageURL ${SHIYIN_USAGE_URL}" "$APP/Contents/Info.plist"
fi
# whisper.cpp 是動態 framework（design §6.2）；SwiftPM 的資源 bundle 放 Resources
ditto "$BIN_DIR/whisper.framework" "$APP/Contents/Frameworks/whisper.framework"
# llama.cpp（Qwen3-ASR，design §32.2）也是動態 framework
ditto "$BIN_DIR/llama.framework" "$APP/Contents/Frameworks/llama.framework"
# 簡轉繁的字表（design §32.5）
ditto Resources/opencc "$APP/Contents/Resources/opencc"
# 會議語言的語言檔（design §41.1），Windows 內嵌同一份
cp Resources/languages.json "$APP/Contents/Resources/languages.json"
# 簡體介面的用語表（design §48.2）：執行時轉不查表的中文
mkdir -p "$APP/Contents/Resources/l10n"
cp Resources/l10n/zh-Hans-terms.tsv "$APP/Contents/Resources/l10n/zh-Hans-terms.tsv"
for bundle in "$BIN_DIR"/*.bundle; do ditto "$bundle" "$APP/Contents/Resources/$(basename "$bundle")"; done
chmod -R u+w "$APP"
if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
# AccentColor（青瓷綠）要編譯成 Assets.car，List 選取色等系統元件才會套用（design §9.3）
xcrun actool Resources/Assets.xcassets --compile "$APP/Contents/Resources" --platform macosx \
  --minimum-deployment-target 26.0 --accent-color AccentColor \
  --output-partial-info-plist "$SCRATCH/assets-partial.plist" >/dev/null
# 介面翻譯（design §16.1）：翻譯表編成各語言的 Localizable.strings；
# app 名稱、權限說明、檔案類型名稱的中文放在 Resources/zh-Hant.lproj/InfoPlist.strings（英文寫在 Info.plist）
xcrun xcstringstool compile Resources/Localizable.xcstrings --language zh-Hans --output-directory "$APP/Contents/Resources" >/dev/null
ditto Resources/zh-Hans.lproj "$APP/Contents/Resources/zh-Hans.lproj"
# 第三方授權（design §12.1、R13.1）：原文放一份；另外包成 Credits.html，系統的「關於拾音」視窗會顯示。
# Credits.html 放在各語言的 lproj（最上面是贊助連結，R13.3），Resources 底下不能再有一份，不然系統會先拿那份
cp Resources/ThirdPartyLicenses.txt "$APP/Contents/Resources/ThirdPartyLicenses.txt"
# 拾音自己的授權（AGPL-3.0，design §12.1、R13.4）：全文附在 app 裡；「關於拾音」第二行寫授權、不提供保證、原始碼在哪
cp LICENSE "$APP/Contents/Resources/License.txt"
/usr/bin/python3 -c 'import html, sys
text = html.escape(open(sys.argv[1], encoding="utf-8").read())
kofi = "https://ko-fi.com/weiwei_chang"
repo = "https://github.com/nintendomustdie/Shiyin/tree/zh-hans-macos"
with open(f"{sys.argv[2]}/zh-Hans.lproj/Credits.html", "w", encoding="utf-8") as f:
    f.write("<!doctype html><html lang=\"zh-Hans\"><meta charset=\"utf-8\">"
            f"<p>拾音简体版以 GNU AGPL-3.0 授权发布，不提供任何保证。<a href=\"{repo}\">源代码</a>。"
            f"<a href=\"{kofi}\">支持上游作者</a>。</p>"
            f"<pre style=\"font: 10px Menlo; white-space: pre-wrap\">{text}</pre>")' \
  Resources/ThirdPartyLicenses.txt "$APP/Contents/Resources"

xattr -cr "$APP"
# 簽章（design §12、R10.7）：有已信任的自簽憑證就用它；沒有就用 ad-hoc，
# 並把 designated requirement 指定成只看 bundle identifier，讓更新後的 app 仍符合同一個要求
SIGN_DIR="$HOME/Library/Application Support/Shiyin-zh-Hans-Signing"
SIGN_KC="$SIGN_DIR/shiyin-signing.keychain-db"
IDENTITY=""
# Developer ID（design §112.2）：要明說才用（SHIYIN_DEVELOPER_ID=1）。過渡版還是自簽的，換的那一版才打開；
# 身分是「Developer ID Application: …（Team ID）」，Team ID 對才算
TEAM_ID="YBKD3L94QR"
DEVELOPER_ID=""
if [ -f "$SIGN_KC" ] && [ -f "$SIGN_DIR/password" ]; then
  security unlock-keychain -p "$(cat "$SIGN_DIR/password")" "$SIGN_KC" 2>/dev/null || true
  if [ "${SHIYIN_DEVELOPER_ID:-}" = "1" ]; then
    IDENTITY="$(security find-identity -v -p codesigning "$SIGN_KC" 2>/dev/null | awk -v team="($TEAM_ID)" '/Developer ID Application:/ && index($0, team) {print $2; exit}')"
    DEVELOPER_ID="$IDENTITY"
  else
    IDENTITY="$(security find-identity -v -p codesigning "$SIGN_KC" 2>/dev/null | awk '/Shiyin Self-Signed/ {print $2; exit}')"
  fi
fi
if [ "${SHIYIN_DEVELOPER_ID:-}" = "1" ] && [ -z "$DEVELOPER_ID" ]; then
  echo "SHIYIN_DEVELOPER_ID=1，但簽章的鑰匙圈（${SIGN_KC}）裡找不到 Team ${TEAM_ID} 的 Developer ID Application 身分" >&2
  exit 1
fi
# codesign 只在鑰匙圈搜尋清單裡找簽章身分（加了 --keychain 也一樣，不然會 no identity found），
# 簽章期間暫時加進清單，簽完或失敗都還原
ORIG_KCS=()
if [ -n "$IDENTITY" ]; then
  while IFS= read -r kc; do ORIG_KCS+=("$kc"); done < <(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"$//')
  restore_keychains() { security list-keychains -d user -s ${ORIG_KCS[@]+"${ORIG_KCS[@]}"}; }
  trap restore_keychains EXIT
  security list-keychains -d user -s "$SIGN_KC" ${ORIG_KCS[@]+"${ORIG_KCS[@]}"}
fi
sign() {
  if [ -n "$DEVELOPER_ID" ]; then
    # 公證的條件：Hardened Runtime、Apple 的時間戳
    codesign --force --sign "$DEVELOPER_ID" --keychain "$SIGN_KC" --options runtime --timestamp "$@"
  elif [ -n "$IDENTITY" ]; then
    codesign --force --sign "$IDENTITY" --keychain "$SIGN_KC" --timestamp=none "$@"
  else
    codesign --force --sign - "$@"
  fi
}
sign "$APP/Contents/Frameworks/whisper.framework"
sign "$APP/Contents/Frameworks/llama.framework"
if [ -n "$DEVELOPER_ID" ]; then
  # entitlements 只有麥克風（Hardened Runtime 下收音要它）；框架先簽、app 最後簽
  sign --identifier "$BUNDLE_ID" --entitlements Resources/Shiyin.entitlements "$APP"
  restore_keychains
  trap - EXIT
  echo "簽章：Developer ID（Team ${TEAM_ID}，Hardened Runtime）"
elif [ -n "$IDENTITY" ]; then
  sign --identifier "$BUNDLE_ID" "$APP"
  restore_keychains
  trap - EXIT
  echo "簽章：Shiyin Self-Signed"
else
  sign --identifier "$BUNDLE_ID" -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
  echo "簽章：ad-hoc（還沒有信任的自簽憑證；執行 scripts/make-signing-cert.sh --trust 後重建，權限才確定能在更新後保留）"
fi
codesign --verify --strict --deep "$APP"
echo "已建置（${CONFIG}）：${APP}（專案裡的 build/Shiyin.app 指向這裡）"

if [ "${1:-}" = "--install" ]; then
  TARGET="$HOME/Applications/拾音简体版.app"
  TARGET_EXECUTABLE="$TARGET/Contents/MacOS/Shiyin"
  if pgrep -f "$TARGET_EXECUTABLE" >/dev/null; then
    echo "結束執行中的拾音…"
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" || true
    for _ in $(seq 1 60); do pgrep -f "$TARGET_EXECUTABLE" >/dev/null || break; sleep 0.5; done
    pgrep -f "$TARGET_EXECUTABLE" >/dev/null && { echo "拾音沒有結束（可能在錄音或工作中，請手動結束後再試）"; exit 1; }
  fi
  mkdir -p "$HOME/Applications"
  if [ -d "$TARGET" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$TARGET/Contents/Info.plist")" != "$BUNDLE_ID" ]; then
    echo "目标路径已有其他应用：$TARGET" >&2
    exit 1
  fi
  rm -rf "$TARGET"
  ditto "$APP" "$TARGET"
  echo "已安裝：$TARGET"
fi
