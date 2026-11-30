#!/bin/bash

LIST=list.csv

printf "\n\n\n"
printf "\n        #######################################################################\n"
printf "           SNATCH PARK MAINBOARD GATED LPR POLE SDCARD CONFIG FILE GENERATOR\n"
printf "           VERSION 5.0\n"
printf "           MAINBOARD V3.x, V4.x, V5.x and V6.x\n\n"
printf "           Developed By: Muhammad Hafiz Bin Mastro"
printf "\n        #######################################################################\n"

printf "\n\n   Continue? [y(yes)/n(no)]: "
read CONT

if [ "$CONT" == "y" ]; then
	mkdir -p Config_Files
	dos2unix *.csv >/dev/null 2>&1
	printf "\n\n"
else
	exit
fi

OLDIFS=$IFS
IFS=","
no=1

while read \
id \
udpPortType \
dhcpEnabled \
ipAddress \
subnetMask \
defaultGateway \
primaryDns \
begateDomain \
controllerDomain \
controllerImageDomain \
firmwareDomain \
logDomain \
begateTcpPort \
controllerTcpPort \
controllerImageTcpPort \
firmwareTcpPort \
logTcpPort \
system \
controllerLocation \
controllerImageLocation \
language; do

	echo $id | grep '#' >/dev/null

	if [ $? -eq 1 ]; then
		printf "   Task $no: Generating config file for Pole ID $id ... "

		cat <<EOF >Config_Files/config-$id.txt
LANGUAGE=$(echo "$language" | tr -d '\r\n')
SYSTEM=$system
ID=$id
UDP_PORT_TYPE=$(echo $udpPortType | tr 'A-Z' 'a-z')
DHCP_ENABLED=$dhcpEnabled
IP_ADDRESS=$ipAddress
SUBNET_MASK=$subnetMask
DEFAULT_GATEWAY=$defaultGateway
PRIMARY_DNS=$primaryDns
BEGATE_TCP_PORT=$begateTcpPort
CONTROLLER_TCP_PORT=$controllerTcpPort
CONTROLLER_IMAGE_TCP_PORT=$controllerImageTcpPort
FIRMWARE_TCP_PORT=$firmwareTcpPort
GATED_LOG_TCP_PORT=$logTcpPort
BEGATE_DOMAIN=$begateDomain
CONTROLLER_LOCATION=$controllerLocation
CONTROLLER_DOMAIN=$controllerDomain
CONTROLLER_IMAGE_LOCATION=$controllerImageLocation
CONTROLLER_IMAGE_DOMAIN=$controllerImageDomain
FIRMWARE_DOMAIN=$firmwareDomain
GATED_LOG_DOMAIN=$logDomain
EOF

		printf "Done.\n"
		no=$((no + 1))
	fi

done <./$LIST

IFS=$OLDIFS

unix2dos Config_Files/* >/dev/null 2>&1

printf "\n\n   Tasks done. Total of $((no - 1)) config files were generated.\n\n"
printf "   Process complete. Press enter to exit..."
read x
exit
