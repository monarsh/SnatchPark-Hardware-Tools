#!/bin/bash
#
# Makes the STM32_Programmer_CLI bundle for the flasher from a local
# STM32CubeProgrammer install. CI downloads this bundle from the GitHub
# release "stm32cubeprog-cli" and puts it next to the flasher program.
#
# Usage: tools/make_cli_bundle.sh [CUBEPROG_DIR] [OUT_DIR]
#   Linux default:   ~/STMicroelectronics/STM32Cube/STM32CubeProgrammer
#   Windows default: C:/Program Files/STMicroelectronics/STM32Cube/STM32CubeProgrammer (Git Bash)
#
# Output: OUT_DIR/STM32CubeProgrammer-CLI-<Linux|Windows>.zip
# Upload: gh release upload stm32cubeprog-cli <zip> --clobber
set -e

case "$(uname -s)" in
	MINGW* | MSYS* | CYGWIN*) OS=Windows; DEF="/c/Program Files/STMicroelectronics/STM32Cube/STM32CubeProgrammer" ;;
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
cp "$SRC/doc/license.txt" "$B/LICENSE_STM32CubeProgrammer.txt"
[ -f "$SRC/bin/version" ] && cp "$SRC/bin/version" "$B/bin/"

if [ $OS = Linux ]; then
	cp "$SRC/bin/STM32_Programmer_CLI" "$B/bin/"
	# Only the libraries from the install folder that the CLI loads.
	ldd "$SRC/bin/STM32_Programmer_CLI" | awk -v d="$SRC" 'index($3, d) == 1 {print $3}' | while read -r l; do
		cp -L "$l" "$B/lib/"
	done
	mkdir -p "$B/Drivers"
	cp -r "$SRC/Drivers/rules" "$B/Drivers/"
else
	# Windows: the CLI and its DLLs are in bin.
	cp "$SRC/bin/STM32_Programmer_CLI.exe" "$SRC"/bin/*.dll "$B/bin/"
	rmdir "$B/lib"
fi

"$B/bin/STM32_Programmer_CLI" --version >/dev/null 2>&1 || { echo "Bundle test failed"; exit 1; }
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
if command -v zip >/dev/null; then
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
