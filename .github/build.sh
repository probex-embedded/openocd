#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail

platform=$1
options=(--prefix=/usr --enable-internal-jimtcl --enable-probex-probe)
if [[ $platform == macos-* ]]; then
	jobs=$(sysctl -n hw.logicalcpu)
	# Limit auto-detected Homebrew dependencies to the library we ship.
	export PKG_CONFIG_LIBDIR="$(brew --prefix libusb)/lib/pkgconfig"
	unset PKG_CONFIG_PATH
	options+=(--disable-werror)
else
	jobs=$(nproc)
	if [[ $platform == windows-x86_64 ]]; then
		options+=(--disable-werror)
	fi
fi

./bootstrap nosubmodule
./configure "${options[@]}"
make -j"$jobs"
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
elif [[ $platform == macos-* ]]; then
	# Resolve libusb relative to the executable even without Homebrew.
	mkdir lib
	usb=$(otool -L bin/openocd | awk '/libusb-1[.]0.*dylib/ {print $1}')
	name=${usb##*/}
	cp "$(brew --prefix libusb)/lib/$name" lib/
	chmod u+w "lib/$name"
	install_name_tool -id "@loader_path/$name" "lib/$name"
	install_name_tool -change "$usb" "@executable_path/../lib/$name" bin/openocd
	for file in "lib/$name" bin/openocd; do
		lipo "$file" -verify_arch "${platform#macos-}"
		codesign --force --sign - "$file"
		codesign --verify "$file"
		otool -L "$file"
		if otool -L "$file" | grep -E '/opt/homebrew/|/usr/local/'; then
			echo "Unexpected Homebrew dependency in $file" >&2
			exit 1
		fi
	done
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
