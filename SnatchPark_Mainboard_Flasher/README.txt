SnatchPark Mainboard Flasher
============================

Flashes the SnatchPark mainboard (STM32F407 / STM32F427) with an ST-LINK (SWD).
The package has STM32_Programmer_CLI in the STM32CubeProgrammer folder.
You do not need to install STM32CubeProgrammer.


Flash map (default addresses)
-----------------------------
  Bootloader       0x08000000   16 KB   sector 0
  Internal Config  0x08004000   16 KB   sector 1    (never erased)
  Update           0x08008000  352 KB   sectors 2-6
  Application      0x08060000  640 KB   sectors 7-11

You can change the start address of each region. Each region ends where the
next one starts. A start address must be a sector start. "Default Addresses"
sets the values above again. Each region erases only its own sectors.


Use
---
Windows: double-click SnatchPark_Mainboard_Flasher.exe
Linux:   ./SnatchPark_Mainboard_Flasher

1. Connect the ST-LINK to the mainboard SWD port. Power the board.
2. Click "Detect Board". The board name shows, and Board is set from the MCU.
3. Select Board (4 Inch LCD Version or 10 Inch LCD Version) and Format (HEX or BIN).
   The files from the HexBinFiles folder fill in:
     0_Bootloader_<file name part>.<hex|bin>
     0_Update_<file name part>.<hex|bin>
     0_Application_<file name part>.<hex|bin>
   You can also select other files with "Browse...".
4. Untick the regions that you do not want to flash.
5. Click "Flash Selected Regions".
6. If "Detect Board" fails, set Mode to "Under Reset" and try again.

File checks:
  .hex: all data must be inside the region.
  .bin: written at the region start. The reset vector must be inside the region.
  A file for STM32F407 cannot go to an STM32F427 board (and the other way).

Boards:
  4 Inch LCD Version    STM32F407ZGT (ID 0x413)   file name part STM32F407ZGT_4InchLCD
  10 Inch LCD Version   STM32F427IGT (ID 0x419)   file name part STM32F427IGT_10InchLCD

Keep the STM32CubeProgrammer folder next to the program.


ST-LINK driver
--------------
Windows: if Windows does not find the ST-LINK, install the ST-LINK USB driver
         (STSW-LINK009 from st.com).
Linux:   to use the ST-LINK without sudo, copy the USB rules one time:
           sudo cp STM32CubeProgrammer/Drivers/rules/*.rules /etc/udev/rules.d/
           sudo udevadm control --reload-rules
         Then plug the ST-LINK in again.


License
-------
STM32_Programmer_CLI is (c) STMicroelectronics, license SLA0048.
See STM32CubeProgrammer/LICENSE_STM32CubeProgrammer.txt.
Use it only with STMicroelectronics devices.
