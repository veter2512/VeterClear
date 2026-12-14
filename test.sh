#!/bin/bash
set -euo pipefail
mkdir -p build modules
swiftc -module-cache-path modules Scan.swift Web.swift tests/main.swift -o build/tests
build/tests
