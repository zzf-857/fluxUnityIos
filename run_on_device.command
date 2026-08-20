#!/bin/bash
# 换皮后的 Unity Discussions 客户端, 安装到 LKphone 真机
set -euo pipefail

cd /Users/LilKing/XcodeProject/UntiyIos
exec fvm dart run tool/flutterw.dart run \
  -d 00008110-001C48302E46201E \
  --release
