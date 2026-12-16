SnatchPark Mainboard Config Generator
=====================================

The bash scripts here are the fallback of the Flutter Config Generator
(the PySide6 GUI was removed in v1.1.0-rc16). They read list.csv in this
folder and write to the Config_Files folder.

1. Edit list.csv (one row for each pole). Keep the header row.


Scripts
-------
Windows: install Git for Windows (Git Bash), then double-click the .bat files.
Linux:   run the .sh files in a terminal.
macOS:   install bash 4 or newer one time (brew install bash, from brew.sh),
         then run the .sh files in Terminal. The macOS bash 3.2 is too old.

  SD Card config files:
    ./SnatchPark_Mainboard_SDCard_Config_Generator.sh [-y] [-x] [-o DIR] [CSV]
      -y  no prompts     -x  also make the Internal HEX files
      -o  output folder (default Config_Files)
      CSV pole list (default list.csv)

  Internal config HEX files:
    ./SnatchPark_Mainboard_Internal_Config_Generator.sh [-y] [-a ADDR] [-o DIR] [FILE|DIR ...]
      -a  base address (default 0x08004000)
      FILE|DIR  config files or folders (default Config_Files)


Output
------
  config-<PoleID>.txt         SD card config (CRLF)
  InternalConfig-<ID>.hex     Intel HEX for the internal flash at 0x08004000
