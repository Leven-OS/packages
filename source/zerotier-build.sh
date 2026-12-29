#!/bin/bash
# SPDX-FileCopyrightText: 2026 Leven OS contributors
# SPDX-License-Identifier: GPL-3.0-or-later
# ZeroTier's client alone (MPL-2.0), without its non-free network controller: zerotier.sh <folder for the deb>
set -euo pipefail
version=1.16.2 release=leven1
sum=2c607f573c6e38815433af289d364a689a203b18b51125f06c4472014d0657f0
url=https://github.com/zerotier/ZeroTierOne/archive/refs/tags/$version.tar.gz
goal=$(realpath "$1") cache=${ZEROTIER_CACHE:-$HOME/.cache/leven/zerotier}
name=leven-zerotier-one_$version-${release}_amd64.deb
# Built once; a change of this script builds it again
key=$(sha256sum "$0" | cut -c1-16)
mkdir -p "$cache/$key"
if [ ! -f "$cache/$key/$name" ]; then
    source=$cache/$version.tar.gz
    echo "$sum  $source" | sha256sum -c --status >/dev/null 2>&1 || curl -fsSL -o "$source" "$url"
    echo "$sum  $source" | sha256sum -c --quiet
    W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
    tar -xzf "$source" -C "$W"; S=$W/ZeroTierOne-$version P=$W/package
    # Nothing of the non-free folder is compiled; the service only needs these names to exist
    rm -rf "$S/nonfree"; mkdir -p "$S/nonfree/controller"
    printf '#pragma once\nnamespace ZeroTier { class EmbeddedNetworkController {}; }\n' >"$S/nonfree/controller/EmbeddedNetworkController.hpp"
    printf '#pragma once\nnamespace ZeroTier { struct RedisConfig {}; }\n' >"$S/nonfree/controller/Redis.hpp"
    printf '#pragma once\n' >"$S/nonfree/controller/PostgreSQL.hpp"
    # No single sign-on (needs Rust), the bundled UPnP so the build machine does not matter
    nice make -C "$S" -j"${CORES:-4}" CC=gcc CXX=g++ ZT_NONFREE=0 ZT_CONTROLLER=0 ZT_SSO_SUPPORTED=0 MINIUPNPC_IS_NEW_ENOUGH= one >"$W/build.log" 2>&1 || { tail -30 "$W/build.log"; exit 1; }
    B=$S/zerotier-one
    # The controller's database and web paths must not be in the program
    ! grep -qaE "FileDB|/controller/network|Source-Available License" "$B" || { echo "zerotier.sh: the non-free controller is in the program"; exit 1; }
    install -D -m755 "$B" "$P/usr/sbin/zerotier-one"; strip "$P/usr/sbin/zerotier-one"
    ln -s zerotier-one "$P/usr/sbin/zerotier-cli"; ln -s zerotier-one "$P/usr/sbin/zerotier-idtool"
    install -D -m644 "$S/debian/zerotier-one.service" "$P/usr/lib/systemd/system/zerotier-one.service"
    # Without this a first boot would turn the service on
    mkdir -p "$P/usr/lib/systemd/system-preset" "$P/usr/share/doc/leven-zerotier-one" "$P/DEBIAN"
    echo "disable zerotier-one.service" >"$P/usr/lib/systemd/system-preset/50-leven-zerotier.preset"
    {
        printf 'ZeroTier One %s, client only, built by Leven OS without the nonfree/ folder.\nSource: %s\nSHA-256: %s\nCopyright: ZeroTier, Inc. and contributors\n' "$version" "$url" "$sum"
        printf '\nBundled code in ext/ keeps its own licences: miniupnpc and libnatpmp (BSD-3-Clause),\nhttp-parser, cpp-httplib, nlohmann/json and prometheus-cpp-lite (MIT).\n'
        for f in miniupnpc/LICENSE libnatpmp/LICENSE http-parser/LICENSE-MIT; do [ ! -f "$S/ext/$f" ] || { printf '\n----- ext/%s\n' "$f"; cat "$S/ext/$f"; }; done
        printf '\n----- everything else: Mozilla Public License 2.0\n\n'; cat "$S/LICENSE-MPL.txt"
    } >"$P/usr/share/doc/leven-zerotier-one/copyright"
    # Libraries the program really needs
    mkdir -p "$W/shlibs/debian"; printf 'Source: z\n\nPackage: z\nArchitecture: any\n' >"$W/shlibs/debian/control"
    depends=$(cd "$W/shlibs" && dpkg-shlibdeps -O "$P/usr/sbin/zerotier-one" 2>/dev/null | sed -n 's/^shlibs:Depends=//p')
    cat >"$P/DEBIAN/control" <<C
Package: leven-zerotier-one
Version: $version-$release
Architecture: amd64
Maintainer: Leven OS contributors <authors@example.invalid>
Section: net
Priority: optional
Depends: $depends, passwd, systemd
Provides: zerotier-one
Conflicts: zerotier-one
Replaces: zerotier-one
Homepage: https://github.com/zerotier/ZeroTierOne
Description: ZeroTier client without the network controller
 Lets the computer join a virtual network, used to reach a server by its ID.
 The service is not turned on; online accounts turn it on when first needed.
C
    # The service drops to this user; it is deliberately not enabled
    printf '#!/bin/sh\nset -e\nif [ "$1" = configure ] && ! getent passwd zerotier-one >/dev/null; then\n    useradd --system --user-group --home-dir /var/lib/zerotier-one --shell /usr/sbin/nologin --no-create-home zerotier-one\nfi\n' >"$P/DEBIAN/postinst"
    printf '#!/bin/sh\nset -e\nif [ "$1" = remove ] && [ -d /run/systemd/system ]; then systemctl disable --now zerotier-one.service >/dev/null 2>&1 || true; fi\n' >"$P/DEBIAN/prerm"
    # The identity and joined networks go only with a purge
    printf '#!/bin/sh\nset -e\nif [ "$1" = purge ]; then rm -rf /var/lib/zerotier-one; userdel zerotier-one 2>/dev/null || true; fi\n' >"$P/DEBIAN/postrm"
    chmod 755 "$P/DEBIAN"/post* "$P/DEBIAN/prerm"
    dpkg-deb --root-owner-group -b "$P" "$cache/$key/$name" >/dev/null
fi
cp "$cache/$key/$name" "$goal/"
# MPL: whoever gets the program must be able to get this source
cp "$cache/$version.tar.gz" "$goal/zerotier-$version-source.tar.gz"
echo "$goal/$name"
