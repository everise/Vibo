#!/usr/bin/env bash
# 在 macOS 主机上构建 Vibo 的 .dmg / .zip 安装包
# 用法：
#   bash scripts/build-mac.sh            # 同时构建 x64 + arm64
#   bash scripts/build-mac.sh x64        # 仅构建 Intel
#   bash scripts/build-mac.sh arm64      # 仅构建 Apple Silicon
#
# 注意：electron-builder 的 mac target 只能在 macOS 上执行
# （codesign / hdiutil / iconutil 都依赖 macOS 工具链）。
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "[build-mac] 错误：必须在 macOS 主机上运行（当前: $(uname -s)）" >&2
  exit 1
fi

ARCH_FLAG="--mac"
case "${1:-}" in
  x64)   ARCH_FLAG="--mac --x64" ;;
  arm64) ARCH_FLAG="--mac --arm64" ;;
  "")    ARCH_FLAG="--mac" ;;        # 默认：x64 + arm64（按 yml 中 target 配置）
  *)
    echo "[build-mac] 未知参数: $1（可选: x64 / arm64 / 留空）" >&2
    exit 1
    ;;
esac

cd "$(dirname "$0")/.."

# 关闭自动签名发现，构建未签名包；如需签名请自行设置 CSC_LINK / CSC_KEY_PASSWORD
export CSC_IDENTITY_AUTO_DISCOVERY=${CSC_IDENTITY_AUTO_DISCOVERY:-false}
# electron-builder 二进制镜像（中国大陆网络环境推荐）
export ELECTRON_BUILDER_BINARIES_MIRROR=${ELECTRON_BUILDER_BINARIES_MIRROR:-https://npmmirror.com/mirrors/electron-builder-binaries/}

echo "[build-mac] 1/2  electron-vite build"
npx electron-vite build

echo "[build-mac] 2/2  electron-builder ${ARCH_FLAG}"
npx electron-builder ${ARCH_FLAG} --config electron-builder.yml

echo "[build-mac] ✅ 构建完成，产物在 release/<version>/"
