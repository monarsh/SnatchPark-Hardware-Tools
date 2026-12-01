SnatchPark Mainboard Config Generator
=====================================

Use the GUI or the scripts. Both give the same output.
Both read list.csv in this folder and write to the Config_Files folder.

1. Edit list.csv (one row for each pole). Keep the header row.


GUI
---
Windows: double-click SnatchPark_Mainboard_Config_Generator.exe
Linux:   ./SnatchPark_Mainboard_Config_Generator

  Tab "SD Card Config"           list.csv -> Config_Files/config-<PoleID>.txt
                                 "Generate Config Files" also saves the table to list.csv.
  Tab "Internal Config"          config-*.txt files -> Intel HEX (one file or many)
                                 Uses the SD Card Output Directory: loads config-*.txt
                                 when the tab opens and writes the .hex files there.


Scripts
-------
Windows: install Git for Windows (Git Bash), then double-click the .bat files.
Linux:   run the .sh files in a terminal.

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
