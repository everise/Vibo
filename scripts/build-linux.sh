#!/usr/bin/env bash
# 在 Linux 主机上构建 Vibo 的 AppImage / deb / tar.gz 安装包
# 用法：
#   bash scripts/build-linux.sh
#
# 系统要求（Debian/Ubuntu 示例）：
#   sudo apt install -y build-essential python3 fakeroot dpkg rpm
# AppImage 还需要 libfuse2：
#   sudo apt install -y libfuse2
set -euo pipefail

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "[build-linux] 错误：必须在 Linux 主机上运行（当前: $(uname -s)）" >&2
  exit 1
fi

cd "$(dirname "$0")/.."

export CSC_IDENTITY_AUTO_DISCOVERY=${CSC_IDENTITY_AUTO_DISCOVERY:-false}
export ELECTRON_BUILDER_BINARIES_MIRROR=${ELECTRON_BUILDER_BINARIES_MIRROR:-https://npmmirror.com/mirrors/electron-builder-binaries/}

echo "[build-linux] 1/2  electron-vite build"
npx electron-vite build

echo "[build-linux] 2/2  electron-builder --linux --x64"
npx electron-builder --linux --x64 --config electron-builder.yml

echo "[build-linux] ✅ 构建完成，产物在 release/<version>/"
echo "  - AppImage : 单文件可移植"
echo "  - deb      : Debian/Ubuntu 包"
echo "  - tar.gz   : 通用归档"
