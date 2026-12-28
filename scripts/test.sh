#!/bin/bash
# 手元でテストを回す。テストは、見た目の回帰テストを撮る端末と同じ、scripts/vrt-simulator.sh が用意する
# 専用のシミュレーター 1 台で回す。
#
#   scripts/test.sh                                   単体テストだけ（30 秒ほど）
#   scripts/test.sh RecordTests SnapshotTests/testRecord
#                                                     選んだ UI テストのクラスかテストだけ（WeightAlbumUITests/ は省ける）
#   scripts/test.sh WeightAlbumTests WeightAlbumUITests 全部（UI テストに 30 分弱かかる）
#
#   scripts/test.sh --record SnapshotTests/testRecord 選んだ見た目の回帰テストで、違いの出た画像を撮り直す
#                                                     （撮り直した回のテストは落ちる）
set -euo pipefail

cd "$(dirname "$0")/.."

if [ "${1:-}" = "--record" ]; then
  shift
  if [ $# -eq 0 ]; then
    echo "--record には、撮り直すテストを付ける（例: scripts/test.sh --record SnapshotTests/testRecord）" >&2
    exit 1
  fi
  export TEST_RUNNER_SNAPSHOT_TESTING_RECORD=failed
fi

tests=()
if [ $# -eq 0 ]; then
  tests=(-only-testing:WeightAlbumTests)
fi
for name in "$@"; do
  case "$name" in
    -*)
      echo "知らないオプション: ${name}（--record は最初に書く）" >&2
      exit 1
      ;;
    WeightAlbumTests* | WeightAlbumUITests*) tests+=("-only-testing:$name") ;;
    *) tests+=("-only-testing:WeightAlbumUITests/$name") ;;
  esac
done

# xcodeproj が古いままだと、pull で足されたファイルがプロジェクトに入らない。足された Clock.swift が入らず、
# Clock が Swift 標準の同じ名前の型と取り違えられて、ビルドが落ちたことがある。毎回 project.yml から作り直す
xcodegen generate --quiet

udid=$(scripts/vrt-simulator.sh)

# Mac の負荷が高いときに UI テストが落ちることがあったので、並べて回さず、1 台で順に回す
xcodebuild test \
  -project WeightAlbum.xcodeproj -scheme WeightAlbum \
  -destination "id=$udid" -derivedDataPath build \
  -parallel-testing-enabled NO \
  -quiet \
  "${tests[@]}"
