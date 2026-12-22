#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
swiftc -swift-version 5 -warnings-as-errors RAU7S/Camera/ShutterBuffer.swift Tests/ShutterBufferTests.swift -o "$temp/shutter"
"$temp/shutter"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift Tests/LibraryTests.swift -o "$temp/library"
"$temp/library"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/FeedLayout.swift Tests/FeedLayoutTests.swift -o "$temp/layout"
"$temp/layout"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Tags.swift Tests/TagsTests.swift -o "$temp/tags"
"$temp/tags"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift RAU7S/Model/FrameStamps.swift Tests/FrameStampsTests.swift -o "$temp/stamps"
"$temp/stamps"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift RAU7S/Model/CommentOrder.swift Tests/CommentOrderTests.swift -o "$temp/order"
"$temp/order"
swiftc -swift-version 5 -warnings-as-errors RAU7S/Model/Library.swift RAU7S/Model/Handle.swift RAU7S/Model/DailyMoment.swift Tests/DailyMomentTests.swift -o "$temp/moment"
"$temp/moment"
