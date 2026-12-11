#!/bin/bash
# Baut Lampe.app.
#   ./build.sh           → build/Lampe.app
#   ./build.sh install   → zusätzlich nach /Applications installieren und neu starten
set -euo pipefail
cd "$(dirname "$0")"

NAME="Lampe"
APP="build/$NAME.app"
DEST="/Applications/$NAME.app"

[ -f Resources/AppIcon.icns ] && [ -d Resources/AppIcon.icon ] || swift tools/Erzeuge-Icon.swift

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -swift-version 5 -O -parse-as-library -target "$(uname -m)-apple-macos26.0" \
	-o "$APP/Contents/MacOS/$NAME" Sources/*.swift

cp Resources/Info.plist "$APP/Contents/Info.plist"
# Symbol: Icon-Composer-Datei (macOS 26, Liquid Glass) per actool, sonst die fertige .icns
if xcrun --find actool >/dev/null 2>&1; then
	xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" --platform macosx \
		--minimum-deployment-target 26.0 --app-icon AppIcon \
		--output-partial-info-plist build/actool-partial.plist >/dev/null
else
	cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

# Apache-Modul, das Hoster-Befehle wie FcgidWrapper in .htaccess ignoriert
HTTPD=/opt/homebrew/opt/httpd
if [ -d "$HTTPD/include/httpd" ]; then
	clang -O2 -bundle -undefined dynamic_lookup -arch "$(uname -m)" \
		-I"$HTTPD/include/httpd" -I/opt/homebrew/opt/apr/include/apr-1 -I/opt/homebrew/opt/apr-util/include/apr-1 \
		-o "$APP/Contents/Resources/mod_lampe_compat.so" apache/mod_lampe_compat.c
else
	echo "Hinweis: Homebrew-httpd fehlt, mod_lampe_compat wird nicht gebaut (brew install httpd)."
fi

codesign --force --deep -s - "$APP" 2>/dev/null
echo "Gebaut: $APP"

if [ "${1:-}" = install ]; then
	pkill -x "$NAME" 2>/dev/null && sleep 2 || true
	rm -rf "$DEST"
	ditto "$APP" "$DEST"
	/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
	open "$DEST"
	echo "Installiert und gestartet: $DEST"
fi
