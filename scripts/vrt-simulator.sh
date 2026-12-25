#!/bin/bash
# 見た目の回帰テストで画面を撮る専用のシミュレーターを用意して起動し、UDID を出力する。
# 手元と CI で同じ条件で撮るため、どちらもこのスクリプトで用意する。
# 既存のシミュレーターを使い回すと、キーボードの種類などの設定が手元と CI で食い違うおそれがあるため、専用の端末を作る
set -euo pipefail

name="WorkoutLog VRT"
runtime="com.apple.CoreSimulator.SimRuntime.iOS-27-0"
device_type="com.apple.CoreSimulator.SimDeviceType.iPhone-17"

# CI では、テストで使わない iOS の機能を止める。作ったばかりの iOS 27 のシミュレーターは、最初の起動で 300 を超えるプロセスを
# 動かす。GitHub の Mac（3 コア・メモリ 7 GB）では、runner のイメージ 20261216 から、この負荷が下がらずにテストが固まるようになった
# （actions/runner-images#15553）。手元の Mac では固まらないので止めない
unused_services=(
  # 壁紙とウィジェット
  com.apple.PosterBoard com.apple.chronod
  # プッシュ通知、メール、ニュース、カレンダー、リマインダー、ホーム
  com.apple.apsd com.apple.amsengagementd com.apple.email.maild com.apple.newsd
  com.apple.calaccessd com.apple.remindd com.apple.homed
  # Siri、ショートカット、提案、Spotlight
  com.apple.assistantd com.apple.siriactionsd com.apple.linkd com.apple.suggestd
  com.apple.intelligenceplatformd com.apple.intelligenceflowd com.apple.searchd
  # ヘルスケアとフィットネス
  com.apple.healthd com.apple.healthappd com.apple.fitcore com.apple.nanotimekitcompaniond
  # 写真とその解析
  com.apple.assetsd com.apple.photoanalysisd com.apple.mediaanalysisd
)

# シミュレーターの launchd が起動のたびに読む、止める機能の一覧を書く。機能が動き出してから止めても負荷は下がらないので、
# 最初に起動する前に書く
disable_unused_services() {
  local dir="/private/var/tmp/com.apple.CoreSimulator.SimDevice.$1"
  mkdir -p "$dir"
  {
    echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    echo '<plist version="1.0"><dict>'
    printf '<key>%s</key><true/>\n' "${unused_services[@]}"
    echo '</dict></plist>'
  } > "$dir/disabled.plist"
}

# 一覧の置き場所は Apple が公開している仕様ではないので、効かなくなったら CI のログで分かるようにする。
# 標準出力は UDID だけにするので、標準エラーに出す
warn_running_services() {
  local running service
  running=$(xcrun simctl spawn "$1" launchctl list | awk '{ print $3 }') || return 0
  for service in "${unused_services[@]}"; do
    if grep -Fxq "$service" <<< "$running"; then
      echo "止めたはずの機能が動いている: $service" >&2
    fi
  done
}

udid=$(xcrun simctl list devices available -j \
  | jq -r --arg runtime "$runtime" --arg name "$name" \
    '.devices[$runtime] // [] | map(select(.name == $name)) | first | .udid // empty')
if [ -z "$udid" ]; then
  udid=$(xcrun simctl create "$name" "$device_type" "$runtime")
  if [ "${CI:-}" = true ]; then disable_unused_services "$udid"; fi
fi

# 起動済みなら boot は失敗するので、失敗を無視する
xcrun simctl boot "$udid" 2>/dev/null || true
xcrun simctl bootstatus "$udid" -b > /dev/null
if [ "${CI:-}" = true ]; then warn_running_services "$udid"; fi

# ステータスバーの時刻・電池・電波を毎回同じ表示にする。上書きは端末を再起動すると消えるので、起動のたびにかける
xcrun simctl status_bar "$udid" override \
  --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --operatorName "" \
  --batteryState charged --batteryLevel 100

echo "$udid"
