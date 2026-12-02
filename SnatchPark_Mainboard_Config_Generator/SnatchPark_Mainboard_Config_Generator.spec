# -*- mode: python ; coding: utf-8 -*-
import sys


a = Analysis(
    ['SnatchPark_Mainboard_Config_Generator.py'],
    pathex=[],
    binaries=[],
    datas=[('icon.ico', '.'), ('icon.png', '.')],
    hiddenimports=[],
    hookspath=[],
    hooksconfig={},
    runtime_hooks=[],
    excludes=[],
    noarchive=False,
    optimize=0,
)
pyz = PYZ(a.pure)

if sys.platform == "darwin":
    # macOS: one .app (onedir). Onefile .app bundles are deprecated in PyInstaller.
    # Built on the runner's own CPU: Apple Silicon (arm64) or Intel (x86_64).
    exe = EXE(
        pyz,
        a.scripts,
        [],
        exclude_binaries=True,
        name='SnatchPark_Mainboard_Config_Generator',
        debug=False,
        bootloader_ignore_signals=False,
        strip=False,
        upx=False,
        console=False,
        disable_windowed_traceback=False,
        argv_emulation=False,
        target_arch=None,
        codesign_identity=None,
        entitlements_file=None,
    )
    coll = COLLECT(exe, a.binaries, a.datas, strip=False, upx=False, name='SnatchPark_Mainboard_Config_Generator')
    app = BUNDLE(
        coll,
        name='SnatchPark_Mainboard_Config_Generator.app',
        icon='icon.ico',
        bundle_identifier='com.snatchpark.configgenerator',
        info_plist={'NSHighResolutionCapable': True},
    )
else:
    exe = EXE(
        pyz,
        a.scripts,
        a.binaries,
        a.datas,
        [],
        name='SnatchPark_Mainboard_Config_Generator',
        debug=False,
        bootloader_ignore_signals=False,
        strip=False,
        upx=True,
        upx_exclude=[],
        runtime_tmpdir=None,
        console=False,
        disable_windowed_traceback=False,
        argv_emulation=False,
        target_arch=None,
        codesign_identity=None,
        entitlements_file=None,
        icon='icon.ico',
    )
