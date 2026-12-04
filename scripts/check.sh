#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
swiftc -parse-as-library Shared/NoticeParser.swift Shared/DeviceServices.swift Tests/Check.swift -o "$dir/check"
"$dir/check"
