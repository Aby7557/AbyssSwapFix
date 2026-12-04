#!/bin/sh
# 构建不安装、不探测内核、不结束设置进程。
set -eu
[ "${1:-roothide}" = roothide ] || { echo 'Only roothide is supported' >&2; exit 2; }
: "${THEOS:?THEOS is required}"
make clean THEOS_PACKAGE_SCHEME=roothide
make package THEOS_PACKAGE_SCHEME=roothide FINALPACKAGE=1 DEBUG=0 THEOS_PACKAGE_DIR=packages/roothide \
    _THEOS_PLATFORM_DPKG_DEB="$PWD/scripts/AbyssSwapFixDpkg.sh" \
    _THEOS_PLATFORM_DPKG_DEB_COMPRESSION=xz
