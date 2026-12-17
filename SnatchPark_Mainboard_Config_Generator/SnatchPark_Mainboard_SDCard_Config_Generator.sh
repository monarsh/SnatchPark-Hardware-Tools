#!/bin/bash
#
# Makes config-<MainboardID>.txt files (CRLF) from a mainboard list CSV.
# Output is the same as the GUI "SD Card Config" tab.
#
# Usage: ./SnatchPark_Mainboard_SDCard_Config_Generator.sh [-y] [-x] [-o DIR] [CSV]
#   -y      Do not ask "Continue?" and do not wait for enter at the end.
#   -x      Also make InternalConfig-<ID>.hex for each new config (runs the Internal script).
#   -o DIR  Output folder. Default: Config_Files
#   CSV     Mainboard list. Default: list.csv (current folder, then script folder)
#
# CSV format is the same as list.csv. Columns are found by header name,
# so the column order can change. The header can start with "#".
# Missing columns get the GUI default value. Rows that start with "#" are skipped.

# macOS has bash 3.2. This script needs bash 4 or newer (declare -A, ${x^^}).
if [ "${BASH_VERSINFO[0]:-0}" -lt 4 ]; then
	for b in /opt/homebrew/bin/bash /usr/local/bin/bash; do
		[ -x "$b" ] && exec "$b" "$0" "$@"
	done
	echo "This script needs bash 4 or newer. On macOS: brew install bash"
	exit 1
fi

OUT_DIR=Config_Files
ASK=1
HEX=0
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

usage() {
	sed -n '6,10s/^# \{0,1\}//p' "$0"
	exit 1
}

while getopts "yxo:h" opt; do
	case $opt in
		y) ASK=0 ;;
		x) HEX=1 ;;
		o) OUT_DIR=$OPTARG ;;
		*) usage ;;
	esac
done
shift $((OPTIND - 1))
[ $# -gt 1 ] && usage

pause_exit() {
	if [ $ASK -eq 1 ]; then
		printf "   Process complete. Press enter to exit..."
		read x
	fi
	exit $1
}

# Column names and default values. The order is the same as list.csv.
HEADERS=(
	"Mainboard ID" "UDP Port Type" "Language" "System"
	"Controller Location" "Controller Image Location"
	"DHCP Enabled" "IP Address" "Subnet Mask" "Default Gateway"
	"Primary DNS" "Begate Domain" "Controller Domain"
	"Controller Image Domain" "Firmware Domain" "Gated Log Domain"
	"Begate TCP Port" "Controller TCP Port"
	"Controller Image TCP Port" "Firmware TCP Port" "Gated Log TCP Port"
)
declare -A DEFAULT=(
	["Mainboard ID"]="" ["UDP Port Type"]="A" ["Language"]="en" ["System"]="anpr"
	["Controller Location"]="local" ["Controller Image Location"]="none"
	["DHCP Enabled"]="1" ["IP Address"]="0.0.0.0" ["Subnet Mask"]="0.0.0.0"
	["Default Gateway"]="0.0.0.0" ["Primary DNS"]="0.0.0.0"
	["Begate Domain"]="begate.snatchpark.com"
	["Controller Domain"]="lprcontroller.snatchpark.com"
	["Controller Image Domain"]="lprconimage.snatchpark.com"
	["Firmware Domain"]="fware.snatchpark.com"
	["Gated Log Domain"]="fware.snatchpark.com"
	["Begate TCP Port"]="5000" ["Controller TCP Port"]="7000"
	["Controller Image TCP Port"]="3123" ["Firmware TCP Port"]="5220"
	["Gated Log TCP Port"]="5230"
)
# Old (v4.0) column names -> current names.
declare -A ALIAS=(
	["Pole ID"]="Mainboard ID"
	["Master Domain"]="Begate Domain"
	["Master TCP Port"]="Begate TCP Port"
)
# Config key order is the same as the GUI and the v5.0 script.
KEYS=(
	"LANGUAGE:Language" "SYSTEM:System" "ID:Mainboard ID" "UDP_PORT_TYPE:UDP Port Type"
	"DHCP_ENABLED:DHCP Enabled" "IP_ADDRESS:IP Address" "SUBNET_MASK:Subnet Mask"
	"DEFAULT_GATEWAY:Default Gateway" "PRIMARY_DNS:Primary DNS"
	"BEGATE_TCP_PORT:Begate TCP Port" "CONTROLLER_TCP_PORT:Controller TCP Port"
	"CONTROLLER_IMAGE_TCP_PORT:Controller Image TCP Port"
	"FIRMWARE_TCP_PORT:Firmware TCP Port" "GATED_LOG_TCP_PORT:Gated Log TCP Port"
	"BEGATE_DOMAIN:Begate Domain" "CONTROLLER_LOCATION:Controller Location"
	"CONTROLLER_DOMAIN:Controller Domain"
	"CONTROLLER_IMAGE_LOCATION:Controller Image Location"
	"CONTROLLER_IMAGE_DOMAIN:Controller Image Domain"
	"FIRMWARE_DOMAIN:Firmware Domain" "GATED_LOG_DOMAIN:Gated Log Domain"
)
# Allowed values. These are the same as the GUI drop-down lists.
declare -A CHOICES=(
	["UDP Port Type"]="A B C D" ["Language"]="en my" ["System"]="anpr gated"
	["Controller Location"]="cloud local none"
	["Controller Image Location"]="cloud local none" ["DHCP Enabled"]="0 1"
)

trim() {
	local s=$1
	s=${s#"${s%%[![:space:]]*}"}
	s=${s%"${s##*[![:space:]]}"}
	printf "%s" "$s"
}

# Returns the problem with one value, or nothing if the value is good.
check_value() {
	local name=$1 val=$2 c
	case $name in
		"Mainboard ID")
			[[ $val =~ ^[0-9]+$ ]] || { echo "not a number"; return; } ;;
		"IP Address" | "Subnet Mask" | "Default Gateway" | "Primary DNS")
			[[ $val =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || { echo "not an IP address"; return; }
			for c in "${BASH_REMATCH[@]:1}"; do
				[ $((10#$c)) -gt 255 ] && { echo "not an IP address"; return; }
			done ;;
		*"TCP Port")
			[[ $val =~ ^[0-9]{1,5}$ ]] && [ $((10#$val)) -le 65535 ] || { echo "not a port (0-65535)"; return; } ;;
		*)
			if [ -n "${CHOICES[$name]}" ]; then
				for c in ${CHOICES[$name]}; do
					[ "${val^^}" == "${c^^}" ] && return
				done
				echo "not one of: ${CHOICES[$name]}"
			fi ;;
	esac
}

printf "\n\n\n"
printf "\n        #######################################################################\n"
printf "           SNATCH PARK MAINBOARD SDCARD CONFIG FILE GENERATOR\n"
printf "           VERSION 6.0\n"
printf "           MAINBOARD V3.x, V4.x, V5.x and V6.x\n\n"
printf "           Developed By: Muhammad Hafiz Bin Mastro"
printf "\n        #######################################################################\n"

if [ $ASK -eq 1 ]; then
	printf "\n\n   Continue? [y(yes)/n(no)]: "
	read CONT
	[ "$CONT" == "y" ] || exit
fi
printf "\n\n"

# Find the CSV file.
if [ $# -eq 1 ]; then
	LIST=$1
elif [ -f list.csv ]; then
	LIST=list.csv
else
	LIST=$SCRIPT_DIR/list.csv
fi
if [ ! -f "$LIST" ]; then
	printf "   Mainboard list not found: %s\n\n" "$LIST"
	pause_exit 1
fi
printf "   Mainboard list: %s\n\n" "$LIST"

mkdir -p "$OUT_DIR" || { printf "   Cannot make folder %s\n\n" "$OUT_DIR"; pause_exit 1; }

# With no header, the columns are in the GUI order.
MAP=("${HEADERS[@]}")
declare -A SEEN
WRITTEN=()
no=0
fail=0
warn=0
line_no=0

# The input file is not changed. CR is removed while reading.
while IFS= read -r line || [ -n "$line" ]; do
	line_no=$((line_no + 1))
	line=${line%$'\r'}
	IFS=, read -r -a cols <<<"$line,"
	for i in "${!cols[@]}"; do
		v=$(trim "${cols[i]}")
		v=${v#\"}
		v=${v%\"}
		cols[i]=$v
	done

	# Header row: "Mainboard ID,..." or "#Mainboard ID,..." (old files: "Pole ID").
	first=$(trim "${cols[0]#\#}")
	[ -n "${ALIAS[$first]}" ] && first=${ALIAS[$first]}
	if [ "$first" == "Mainboard ID" ]; then
		MAP=()
		unknown=()
		for c in "${cols[@]}"; do
			c=$(trim "${c#\#}")
			[ -n "${ALIAS[$c]}" ] && c=${ALIAS[$c]}
			if [ -n "${DEFAULT[$c]+x}" ]; then
				MAP+=("$c")
			else
				MAP+=("")
				[ -n "$c" ] && unknown+=("$c")
			fi
		done
		if [ ${#unknown[@]} -gt 0 ]; then
			printf "   WARN  Line %d: ignored columns: %s\n" $line_no "$(IFS=,; echo "${unknown[*]}")"
			warn=$((warn + 1))
		fi
		continue
	fi

	# Skip comment rows and empty rows.
	[[ ${cols[0]} == \#* ]] && continue
	[ -z "$(printf "%s" "${cols[*]}" | tr -d ' ')" ] && continue

	declare -A val=()
	for h in "${HEADERS[@]}"; do
		val[$h]=${DEFAULT[$h]}
	done
	for i in "${!cols[@]}"; do
		h=${MAP[i]}
		[ -n "$h" ] && val[$h]=${cols[i]}
	done

	id=${val["Mainboard ID"]}
	if [ -z "$id" ]; then
		printf "   SKIP  Line %d: no Mainboard ID\n" $line_no
		continue
	fi

	for h in "${HEADERS[@]}"; do
		problem=$(check_value "$h" "${val[$h]}")
		if [ -n "$problem" ]; then
			printf "   WARN  Mainboard %s: %s \"%s\" is %s\n" "$id" "$h" "${val[$h]}" "$problem"
			warn=$((warn + 1))
		fi
	done
	if [ -n "${SEEN[$id]}" ]; then
		printf "   WARN  Mainboard %s: also on line %s. The file is overwritten.\n" "$id" "${SEEN[$id]}"
		warn=$((warn + 1))
	fi
	SEEN[$id]=$line_no

	out="$OUT_DIR/config-$id.txt"
	{
		for k in "${KEYS[@]}"; do
			key=${k%%:*}
			v=${val[${k#*:}]}
			[ "$key" == "UDP_PORT_TYPE" ] && v=${v,,}
			printf "%s=%s\r\n" "$key" "$v"
		done
	} >"$out" || { printf "   FAIL  Mainboard %s: cannot write %s\n" "$id" "$out"; fail=$((fail + 1)); continue; }

	WRITTEN+=("$out")
	no=$((no + 1))
	printf "   Task %d: Generating config file for Mainboard ID %s ... Done.\n" $no "$id"
done <"$LIST"

printf "\n\n   Tasks done. %d config files were generated, %d failed, %d warnings. Output: %s\n\n" $no $fail $warn "$OUT_DIR"

if [ $HEX -eq 1 ] && [ $no -gt 0 ]; then
	bash "$SCRIPT_DIR/SnatchPark_Mainboard_Internal_Config_Generator.sh" -y -o "$OUT_DIR" "${WRITTEN[@]}" || fail=$((fail + 1))
fi

[ $no -gt 0 ] && [ $fail -eq 0 ] && pause_exit 0 || pause_exit 1
