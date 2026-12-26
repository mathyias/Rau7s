#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift Tests/LibraryTests.swift -o "$temp/library"
"$temp/library"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/FeedLayout.swift Tests/FeedLayoutTests.swift -o "$temp/layout"
"$temp/layout"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Tags.swift Tests/TagsTests.swift -o "$temp/tags"
"$temp/tags"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift RAU7S/Model/CommentOrder.swift Tests/CommentOrderTests.swift -o "$temp/order"
"$temp/order"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift RAU7S/Model/Song.swift Tests/SongTests.swift -o "$temp/song"
"$temp/song"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift RAU7S/Model/Tags.swift RAU7S/Model/Taste.swift Tests/TasteTests.swift -o "$temp/taste"
"$temp/taste"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift RAU7S/Model/Song.swift RAU7S/Model/WordRoom.swift Tests/WordRoomTests.swift -o "$temp/words"
"$temp/words"
