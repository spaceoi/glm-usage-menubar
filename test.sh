#!/bin/bash
# 运行单元测试（只编译纯逻辑文件，无需打包 .app）
set -euo pipefail
cd "$(dirname "$0")"

# Swift 的顶层语句只能写在 main.swift 里，测试文件复制到临时目录改名后编译
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp Tests/AutoResetPolicyTests.swift "$WORK/main.swift"
swiftc -o "$WORK/tests" AutoResetPolicy.swift "$WORK/main.swift"
"$WORK/tests"
