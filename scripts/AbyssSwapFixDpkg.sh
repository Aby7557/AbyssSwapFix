#!/bin/sh
# 固定Theos的dm.pl保留宿主uid/gid；macOS无fakeroot时不能生成安全归属。
# 使用dpkg官方无特权归属规范化，直接在最终tar头写入0:0，不改变源码权限。
set -eu
exec dpkg-deb --root-owner-group "$@"
