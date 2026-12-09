@echo off
setlocal
set "LARPDEV_FOUR_WORKERS=1"
call "%~dp0series-x.cmd" %*
