#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail

platform=$1
options=(--prefix=/usr --enable-internal-jimtcl --enable-probex-probe)
if [[ $platform == windows-x86_64 ]]; then
	options+=(--disable-werror)
fi

./bootstrap nosubmodule
./configure "${options[@]}"
make -j"$(nproc)"
if [[ $platform == linux-x86_64 ]]; then
	make check
fi

mkdir -p dist/packages
make install-strip DESTDIR="$PWD/dist"
cp COPYING README.md dist/usr/
cd dist
mv usr "openocd-$platform"
cd "openocd-$platform"

if [[ $platform == windows-x86_64 ]]; then
	# Bundle runtime libraries from the UCRT64 toolchain.
	ldd bin/openocd.exe | awk '$3 ~ /^\/ucrt64\/bin\// {print $3}' |
		while read -r dll; do cp "$dll" bin/; done
	# Test without the toolchain DLLs on PATH.
	export PATH=/usr/bin
fi

# Stop before hardware initialization.
bin/openocd -s share/openocd/scripts -f interface/probex-probe.cfg -c shutdown
bin/openocd -s share/openocd/scripts -c "adapter driver probex-probe-dap" \
	-c "transport select swd" -f target/stm32f4x.cfg -c shutdown

cd ..
if [[ $platform == windows-x86_64 ]]; then
	zip -qr "packages/openocd-$platform.zip" "openocd-$platform"
else
	tar -czf "packages/openocd-$platform.tar.gz" "openocd-$platform"
fi
