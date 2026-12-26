#!/bin/zsh
set -e
cd "$(dirname "$0")"
bin=$(mktemp -t dotork-tests)
trap 'rm -f "$bin"' EXIT
swiftc -o "$bin" Sources/Core.swift Sources/Config.swift Sources/AppControl.swift Tests/main.swift
"$bin"
