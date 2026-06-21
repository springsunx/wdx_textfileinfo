#!/bin/sh

VERSION=$(sed -n 's/^version=//p' pluginst.inf)

KERNEL=$(uname -s)
case $KERNEL in
    Darwin)
        SYS=macos
        ;;
    *)
        SYS=$(echo $KERNEL | tr '[:upper:]' '[:lower:]')
        ;;
esac

zip \
    "wdx_textfileinfo_${VERSION}_${SYS}.zip" \
    LICENSE.txt \
    README.md \
    textfileinfo.wdx \
    textfileinfo.wdx64 \
    pluginst.inf
