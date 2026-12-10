#!/bin/bash
#
# Makes the STM32_Programmer_CLI bundle for the flasher from a local
# STM32CubeProgrammer install. CI downloads this bundle from the GitHub
# release "stm32cubeprog-cli" and puts it next to the flasher program.
#
# Usage: tools/make_cli_bundle.sh [CUBEPROG_DIR] [OUT_DIR]
#   Linux default:   ~/STMicroelectronics/STM32Cube/STM32CubeProgrammer
#   Windows default: C:/Program Files/STMicroelectronics/STM32Cube/STM32CubeProgrammer (Git Bash)
#   macOS default:   /Applications/STMicroelectronics/STM32Cube/STM32CubeProgrammer/
#                    STM32CubeProgrammer.app/Contents/Resources (bin/ is there in 2.24.0)
#   ARCH.txt in a macOS bundle shows the CLI architectures (lipo -archs).
#   CI (.github/workflows/cli-bundle.yml) runs this script and renames the macOS zip
#   to -macOS-AppleSilicon or -macOS-Intel.
#
# Output: OUT_DIR/STM32CubeProgrammer-CLI-<Linux|Windows|macOS>.zip
# Upload: gh release upload stm32cubeprog-cli <zip> --clobber
set -e

case "$(uname -s)" in
	MINGW* | MSYS* | CYGWIN*) OS=Windows; DEF="/c/Program Files/STMicroelectronics/STM32Cube/STM32CubeProgrammer" ;;
	Darwin) OS=macOS; DEF="/Applications/STMicroelectronics/STM32Cube/STM32CubeProgrammer/STM32CubeProgrammer.app/Contents/Resources" ;;
	*) OS=Linux; DEF="$HOME/STMicroelectronics/STM32Cube/STM32CubeProgrammer" ;;
esac
SRC=${1:-$DEF}
OUT=${2:-.}
[ -d "$SRC/bin" ] || { echo "STM32CubeProgrammer not found: $SRC"; exit 1; }

TMP=$(mktemp -d)
B="$TMP/STM32CubeProgrammer"
mkdir -p "$B/bin" "$B/lib"
cp -r "$SRC/Data_Base" "$B/"
cp -r "$SRC/bin/FlashLoader" "$B/bin/"
LIC="$SRC/doc/license.txt"
# macOS: SRC is <install>/STM32CubeProgrammer.app/Contents/Resources, doc/ can be 3 levels up.
for up in .. ../.. ../../..; do
	[ -f "$LIC" ] || LIC=$(find "$SRC/$up" -maxdepth 3 -iname 'license*.txt' 2>/dev/null | sort | head -n 1)
done
[ -f "$LIC" ] || { echo "License text not found near $SRC:"; find "$SRC/../../.." -maxdepth 6 -iname '*licen*' 2>/dev/null | head -n 20; rm -rf "$TMP"; exit 1; }
echo "License: $LIC"
cp "$LIC" "$B/LICENSE_STM32CubeProgrammer.txt"
[ -f "$SRC/bin/version" ] && cp "$SRC/bin/version" "$B/bin/"

if [ $OS = Linux ]; then
	cp "$SRC/bin/STM32_Programmer_CLI" "$B/bin/"
	# Only the libraries from the install folder that the CLI loads.
	ldd "$SRC/bin/STM32_Programmer_CLI" | awk -v d="$SRC" 'index($3, d) == 1 {print $3}' | while read -r l; do
		cp -L "$l" "$B/lib/"
	done
	mkdir -p "$B/Drivers"
	cp -r "$SRC/Drivers/rules" "$B/Drivers/"
elif [ $OS = macOS ]; then
	# macOS: the CLI and its dylibs are in bin and lib. Keep the same layout,
	# so the @executable_path/@rpath links of the CLI still work.
	cp -a "$SRC/bin/STM32_Programmer_CLI" "$B/bin/"
	find "$SRC/bin" -maxdepth 1 \( -name '*.dylib' -o -name '*.framework' \) -exec cp -a {} "$B/bin/" \;
	if [ -d "$SRC/lib" ]; then cp -a "$SRC/lib/." "$B/lib/"; else rmdir "$B/lib"; fi
	[ -d "$SRC/Frameworks" ] && cp -a "$SRC/Frameworks" "$B/"
	# 2.24.0: the CLI rpath is "@executable_path/." (bin), but the Qt frameworks are elsewhere in the
	# .app. Copy each missing @rpath library (and the libraries it needs) into bin.
	APP_ROOT="$SRC/../../.."   # the install folder that holds the .app
	for pass in 1 2 3 4; do
		missing=0
		for f in "$B/bin/STM32_Programmer_CLI" "$B"/bin/*.dylib "$B"/bin/*.framework/Versions/A/*; do
			[ -f "$f" ] || continue
			for rel in $(otool -L "$f" 2>/dev/null | awk '$1 ~ /^@rpath\// {sub("@rpath/", "", $1); print $1}'); do
				[ -e "$B/bin/$rel" ] && continue
				top=${rel%%/*}   # X.framework or libX.dylib
				hit=$(find "$APP_ROOT" -path "*/$rel" -not -path "$B/*" 2>/dev/null | head -n 1)
				[ -n "$hit" ] || { echo "Not found in the install: $rel"; continue; }
				src_top=${hit%/"$rel"}/$top
				echo "Add to bin: $top (from ${src_top#"$APP_ROOT/"})"
				cp -a "$src_top" "$B/bin/"
				missing=1
			done
		done
		[ $missing = 0 ] && break
	done
	lipo -archs "$B/bin/STM32_Programmer_CLI" > "$B/ARCH.txt" 2>/dev/null || echo unknown > "$B/ARCH.txt"
	echo "CLI architectures: $(cat "$B/ARCH.txt")"
else
	# Windows: the CLI and its DLLs are in bin.
	cp "$SRC/bin/STM32_Programmer_CLI.exe" "$SRC"/bin/*.dll "$B/bin/"
	rmdir "$B/lib"
fi

if ! "$B/bin/STM32_Programmer_CLI" --version >/dev/null 2>&1; then
	echo "Bundle test failed. A library is missing:"
	"$B/bin/STM32_Programmer_CLI" --version 2>&1 | tail -n 5
	[ $OS = macOS ] && otool -L "$SRC/bin/STM32_Programmer_CLI"
	rm -rf "$TMP"
	exit 1
fi
VER=$("$B/bin/STM32_Programmer_CLI" --version 2>&1 | sed -n 's/.*version: *\([0-9.]*\).*/\1/p' | head -n 1)
echo "$VER" > "$B/CLI_VERSION.txt"
WANT=$(tr -d '[:space:]' < "$(dirname "$0")/CLI_VERSION" 2>/dev/null || true)
if [ -n "$WANT" ] && [ "$VER" != "$WANT" ]; then
	echo "STM32CubeProgrammer is $VER. CI needs $WANT (tools/CLI_VERSION). Install $WANT first."
	rm -rf "$TMP"
	exit 1
fi

mkdir -p "$OUT"
ZIP="$(cd "$OUT" && pwd)/STM32CubeProgrammer-CLI-$OS.zip"
rm -f "$ZIP"
# Zip tool: zip, 7z in PATH, 7-Zip in Program Files, then PowerShell (Windows).
SEVENZIP=$(command -v 7z || true)
for p in "/c/Program Files/7-Zip/7z.exe" "/c/Program Files (x86)/7-Zip/7z.exe"; do
	[ -z "$SEVENZIP" ] && [ -f "$p" ] && SEVENZIP=$p
done
if [ $OS = macOS ]; then
	# ditto keeps the symlinks of the dylibs.
	(cd "$TMP" && ditto -c -k --keepParent STM32CubeProgrammer "$ZIP")
elif command -v zip >/dev/null; then
	(cd "$TMP" && zip -qr "$ZIP" STM32CubeProgrammer)
elif [ -n "$SEVENZIP" ]; then
	(cd "$TMP" && "$SEVENZIP" a -tzip "$ZIP" STM32CubeProgrammer >/dev/null)
elif command -v powershell >/dev/null; then
	powershell -NoProfile -Command "Compress-Archive -Path '$(cygpath -w "$B")' -DestinationPath '$(cygpath -w "$ZIP")' -Force"
else
	echo "No zip tool found. Install 7-Zip."
	rm -rf "$TMP"
	exit 1
fi
rm -rf "$TMP"
echo "OK  $ZIP (STM32CubeProgrammer $VER, $(du -h "$ZIP" | cut -f1))"
