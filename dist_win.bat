@echo off

for /F "skip=1 tokens=1,2 delims==" %%i in (pluginst.inf) do ^
if "%%i" == "version" (
    set VERSION=%%j
)

zip wdx_textfileinfo_%VERSION%_win.zip textfileinfo.wdx textfileinfo.wdx64 pluginst.inf README.md LICENSE.txt
