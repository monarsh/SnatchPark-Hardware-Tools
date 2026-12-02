#!/bin/bash
#
# Wraps config-<ID>.txt files in Intel HEX for the mainboard internal flash.
# Output is the same as the GUI "Internal Config" tabs.
#
# Payload at BASE: [CRC16-MODBUS LE][length LE][ASCII config, LF line ends]
#
# Usage: ./SnatchPark_Mainboard_Internal_Config_Generator.sh [-y] [-a ADDR] [-o DIR] [FILE|DIR ...]
#   -y       Do not ask "Continue?" and do not wait for enter at the end.
#   -a ADDR  Base address in hex. Default: 0x08004000
#   -o DIR   Output folder. Default: Config_Files
#   FILE|DIR Config files, or folders with config-*.txt. Default: Config_Files

# macOS has bash 3.2. This script needs bash 4 or newer (declare -A, ${x^^}).
if [ "${BASH_VERSINFO[0]:-0}" -lt 4 ]; then
	for b in /opt/homebrew/bin/bash /usr/local/bin/bash; do
		[ -x "$b" ] && exec "$b" "$0" "$@"
	done
	echo "This script needs bash 4 or newer. On macOS: brew install bash"
	exit 1
fi

BASE_ADDR=0x08004000
OUT_DIR=Config_Files
ASK=1
CHUNK=32

usage() {
	sed -n '8,13s/^# \{0,1\}//p' "$0"
	exit 1
}

while getopts "ya:o:h" opt; do
	case $opt in
		y) ASK=0 ;;
		a) BASE_ADDR=$OPTARG ;;
		o) OUT_DIR=$OPTARG ;;
		*) usage ;;
	esac
done
shift $((OPTIND - 1))

pause_exit() {
	if [ $ASK -eq 1 ]; then
		printf "   Process complete. Press enter to exit..."
		read x
	fi
	exit $1
}

printf "\n\n\n"
printf "\n        #######################################################################\n"
printf "           SNATCH PARK MAINBOARD INTERNAL CONFIG HEX GENERATOR\n"
printf "           VERSION 1.0\n"
printf "           Base address: %s\n\n" "$BASE_ADDR"
printf "           Developed By: Muhammad Hafiz Bin Mastro"
printf "\n        #######################################################################\n"

if [ $ASK -eq 1 ]; then
	printf "\n\n   Continue? [y(yes)/n(no)]: "
	read CONT
	[ "$CONT" == "y" ] || exit
fi
printf "\n\n"

if ! [[ $BASE_ADDR =~ ^(0[xX])?[0-9A-Fa-f]+$ ]]; then
	printf "   Invalid base address: %s. Use hex format like 0x08004000.\n\n" "$BASE_ADDR"
	pause_exit 1
fi
BASE=$((16#${BASE_ADDR#0[xX]}))

# Collect the input files.
[ $# -eq 0 ] && set -- Config_Files
FILES=()
for arg in "$@"; do
	if [ -d "$arg" ]; then
		for f in "$arg"/config-*.txt; do
			[ -f "$f" ] && FILES+=("$f")
		done
	elif [ -f "$arg" ]; then
		FILES+=("$arg")
	else
		printf "   SKIP  %s: not found\n" "$arg"
	fi
done

if [ ${#FILES[@]} -eq 0 ]; then
	printf "   No config files found. Run the SD Card generator first, or give files.\n\n"
	pause_exit 1
fi

mkdir -p "$OUT_DIR"

# Print one Intel HEX record. Args: type address(16 bit) data bytes (decimal)...
hex_record() {
	local type=$1 addr=$2
	shift 2
	local n=$# sum line b
	sum=$((n + (addr >> 8) + (addr & 0xFF) + type))
	printf -v line ":%02X%04X%02X" $n $addr $type
	for b in "$@"; do
		printf -v line "%s%02X" "$line" $b
		sum=$((sum + b))
	done
	printf "%s%02X\n" "$line" $(((0x100 - (sum & 0xFF)) & 0xFF))
}

declare -A SEEN
ok=0
fail=0

for f in "${FILES[@]}"; do
	name=$(basename "$f")

	# Read the bytes. Change CRLF and lone CR to LF (the same as Python text mode).
	raw=($(od -An -v -tu1 "$f"))
	payload=()
	bad=0
	for ((i = 0; i < ${#raw[@]}; i++)); do
		b=${raw[i]}
		if [ "$b" -eq 13 ]; then
			[ "${raw[i + 1]}" == "10" ] && continue
			b=10
		fi
		[ "$b" -gt 127 ] && bad=1
		payload+=("$b")
	done
	if [ $bad -eq 1 ]; then
		printf "   FAIL  %s: file contains non-ASCII characters\n" "$name"
		fail=$((fail + 1))
		continue
	fi
	n=${#payload[@]}
	if [ $n -eq 0 ] || [ "${payload[n - 1]}" -ne 10 ]; then
		payload+=(10)
		n=$((n + 1))
	fi
	if [ $n -gt 65535 ] || [ $((BASE + n + 4)) -gt 4294967296 ]; then
		printf "   FAIL  %s: base address out of range\n" "$name"
		fail=$((fail + 1))
		continue
	fi

	# Gate ID from the first "ID=" line. Unsafe characters become "_".
	id=$(tr -d '\r' < "$f" | sed -n 's/^ID=\(.\{1,\}\)$/\1/p' | head -n 1)
	id=$(printf "%s" "$id" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
	[ -z "$id" ] && id=0000
	safe_id=$(printf "%s" "$id" | LC_ALL=C sed 's/[^A-Za-z0-9_.-]/_/g')
	[ -z "$safe_id" ] && safe_id=0000
	if [ -n "${SEEN[$safe_id]}" ]; then
		printf "   WARN  %s: ID %s is also in %s. The file is overwritten.\n" "$name" "$safe_id" "${SEEN[$safe_id]}"
	fi
	SEEN[$safe_id]=$name

	# CRC16-MODBUS of the payload.
	crc=0xFFFF
	for b in "${payload[@]}"; do
		crc=$((crc ^ b))
		for ((k = 0; k < 8; k++)); do
			if ((crc & 1)); then
				crc=$(((crc >> 1) ^ 0xA001))
			else
				crc=$((crc >> 1))
			fi
		done
	done

	data=($((crc & 0xFF)) $((crc >> 8)) $((n & 0xFF)) $((n >> 8)) "${payload[@]}")
	total=${#data[@]}

	out="$OUT_DIR/InternalConfig-$safe_id.hex"
	{
		upper=-1
		off=0
		while [ $off -lt $total ]; do
			abs=$((BASE + off))
			if [ $(((abs >> 16) & 0xFFFF)) -ne $upper ]; then
				upper=$(((abs >> 16) & 0xFFFF))
				hex_record 4 0 $((upper >> 8)) $((upper & 0xFF))
			fi
			lower=$((abs & 0xFFFF))
			len=$CHUNK
			[ $((total - off)) -lt $len ] && len=$((total - off))
			[ $((0x10000 - lower)) -lt $len ] && len=$((0x10000 - lower))
			hex_record 0 $lower "${data[@]:off:len}"
			off=$((off + len))
		done
		echo ":00000001FF"
	} > "$out" || { printf "   FAIL  %s: cannot write %s\n" "$name" "$out"; fail=$((fail + 1)); continue; }

	printf "   OK    %-22s -> %s  (payload %d bytes, CRC16 0x%04X)\n" "$name" "$(basename "$out")" $n $crc
	ok=$((ok + 1))
done

printf "\n\n   Tasks done. %d succeeded, %d failed. Output: %s\n\n" $ok $fail "$OUT_DIR"
[ $fail -eq 0 ] && pause_exit 0 || pause_exit 1
