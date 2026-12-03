@echo off
chcp 65001 >nul
cd /d D:\cinema-camera-ios
echo Enviando o Cinema Camera para o GitHub...
echo Se abrir uma janela do GitHub, entre na sua conta e clique em Authorize.
git push -u origin main --force
echo.
echo Pronto. A compilacao comeca sozinha em github.com/paulohtmedeiros-lang/cinema-camera/actions
pause
