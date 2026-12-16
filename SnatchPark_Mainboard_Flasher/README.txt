SnatchPark_Mainboard_Flasher (scripts only)
===========================================

The PySide6 Flasher GUI was removed in v1.1.0-rc20. Use the Flutter Flasher
(flutter/apps/flasher, README.txt there is the user guide).

This folder keeps:
  flasher_core.py, firmware_store.py   reference for the test fixtures
                                        (tools/flasher_fixtures.py, make_progress_vector.py,
                                        make_store_vector.py)
  firmware_download.py, tools/download_firmware.py
                                        download the firmwares from the command line
  tools/CLI_VERSION, install_cubeprog.py, make_cli_bundle.sh
                                        the STM32_Programmer_CLI bundle (cli-bundle.yml)
