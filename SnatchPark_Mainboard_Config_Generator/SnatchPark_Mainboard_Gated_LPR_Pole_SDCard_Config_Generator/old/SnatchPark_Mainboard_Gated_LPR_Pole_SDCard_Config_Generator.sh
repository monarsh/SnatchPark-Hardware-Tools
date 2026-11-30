#!/bin/bash

LIST=list.csv

printf "\n\n\n"
printf "\n        #######################################################################\n"
printf "           SNATCH PARK MAINBOARD GATED LPR POLE SDCARD CONFIG FILE GENERATOR\n"
printf "           VERSION 4.0\n"
printf "           (SPECIFIC FOR FIRMWARE V4.0.0 & ABOVE)\n"
printf "           (MAINBOARD V3.x, V4.x, V5.x and V6.x COMPATIBLE)\n\n"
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
masterDomain \
controllerDomain \
controllerImageDomain \
firmwareDomain \
masterTcpPort \
controllerTcpPort \
controllerImageTcpPort \
firmwareTcpPort; do

	echo $id | grep '#' >/dev/null

	if [ $? -eq 1 ]; then
		printf "   Task $no: Generating config file for Pole ID $id ... "

		cat <<EOF >Config_Files/config-$id.txt
#######################################################################################################################
Note:

Compulsory to follow config template as below:

	ID=XXXXXX
	UDP_PORT_TYPE=A/B/C/D
	DHCP_ENABLED=1/0
	IP_ADDRESS=XXX.XXX.XXX.XXX
	SUBNET_MASK=XXX.XXX.XXX.XXX
	DEFAULT_GATEWAY=XXX.XXX.XXX.XXX
	PRIMARY_DNS=XXX.XXX.XXX.XXX
	MASTER_TCP_PORT=XXXX
	CONTROLLER_TCP_PORT=XXXX
	CONTROLLER_IMAGE_TCP_PORT=XXXX
	FIRMWARE_TCP_PORT=XXXX
	MASTER_DOMAIN=xxx.xxxxxxx.xxx
	CONTROLLER_DOMAIN=xxx.xxxxxxx.xxx
	CONTROLLER_IMAGE_DOMAIN=xxx.xxxxxxx.xxx
	FIRMWARE_DOMAIN=xxx.xxxxxxx.xxx

Static IP Address: set DHCP_ENABLED=0, set IP_ADDRESS, SUBNET_MASK, DEFAULT_GATEWAY and PRIMARY_DNS.
Dynamic IP Address: set DHCP_ENABLED=1, leave untouch/default IP_ADDRESS, SUBNET_MASK, DEFAULT_GATEWAY and PRIMARY_DNS.
#######################################################################################################################*


ID=$id
UDP_PORT_TYPE=$udpPortType
DHCP_ENABLED=$dhcpEnabled
IP_ADDRESS=$ipAddress
SUBNET_MASK=$subnetMask
DEFAULT_GATEWAY=$defaultGateway
PRIMARY_DNS=$primaryDns
MASTER_TCP_PORT=$masterTcpPort
CONTROLLER_TCP_PORT=$controllerTcpPort
CONTROLLER_IMAGE_TCP_PORT=$controllerImageTcpPort
FIRMWARE_TCP_PORT=$firmwareTcpPort
MASTER_DOMAIN=$masterDomain
CONTROLLER_DOMAIN=$controllerDomain
CONTROLLER_IMAGE_DOMAIN=$controllerImageDomain
FIRMWARE_DOMAIN=$firmwareDomain
EOF

		printf "Done.\n"
		no=$((no + 1))
	fi

done <./$LIST

IFS=$OLDIFS

printf "\n\n   Tasks done. Total of $((no - 1)) config files were generated.\n\n"
printf "   Process complete. Press enter to exit..."
read x
exit
