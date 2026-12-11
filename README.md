# Lampe

Schlanker lokaler Webserver für macOS als Ersatz für MAMP: eine Menüleisten-App, die Apache und PHP-FPM aus Homebrew startet. Für jeden Unterordner des Webroots lässt sich eine eigene PHP-Version festlegen.

## Funktionsweise

- **Apache** (`brew install httpd`) läuft mit einer eigenen Konfiguration aus `~/Library/Application Support/Lampe/conf/httpd.conf` im Vordergrund als Kindprozess der App. Er lauscht standardmäßig auf `localhost:8888`. Seiten sind unter `http://localhost:8888/<ordner>/` erreichbar.
- **PHP**: Für jede benötigte Version läuft ein eigenes `php-fpm` (aus `shivammathur/php`) auf einem festen Port: 9000 + Version, also 8.4 → 9084 und 7.3 → 9073. Mit `pm = ondemand` belegt ein FPM ohne Anfragen kaum Speicher.
- **Version je Ordner**: In jedem `<Directory>`-Block der Apache-Konfiguration gibt ein `SetHandler "proxy:fcgi://127.0.0.1:90xx"` die Version vor. Die Reihenfolge der Auswahl:
  1. die im Fenster gewählte Version,
  2. die Version aus einer Hetzner-Zeile in der `.htaccess` (`FcgidWrapper …php82-fcgi-starter.fcgi` → 8.2),
  3. die Standard-Version.
  Ist die gewünschte Version nicht installiert, nutzt der Ordner die Standard-Version, und das Fenster zeigt eine Schaltfläche zum Installieren.
- **`mod_lampe_compat`** (`apache/mod_lampe_compat.c`) nimmt Hoster-Befehle wie `FcgidWrapper` in `.htaccess`-Dateien an und ignoriert sie. Ohne das Modul antwortet Apache mit Fehler 500.
- Änderungen im Fenster greifen sofort per sanftem Neustart von Apache (SIGUSR1).
- Beim Beenden der App stoppen alle Prozesse. Reste nach einem Absturz beendet die App beim nächsten Start anhand der PID-Dateien in `run/`.
- `display_errors` ist an. PHP-Fehler landen zusätzlich in `logs/php-X.Y-error.log`. Für die `php.ini` gilt die jeweilige Homebrew-Datei (`/opt/homebrew/etc/php/X.Y/php.ini`).

## Bauen

    ./build.sh            # build/Lampe.app
    ./build.sh install    # nach /Applications installieren und starten

Zum Bauen werden Xcode bzw. die Command Line Tools und `brew install httpd` benötigt (für die Header von `mod_lampe_compat`). Beim ersten Start installiert die App fehlende Komponenten auf Knopfdruck per Homebrew.

## Symbol

Das Motiv ist eine orange Schreibtischlampe, deren Lichtkegel auf `</>` fällt. `tools/Erzeuge-Icon.swift` zeichnet es und erzeugt daraus:
- `Resources/AppIcon.icon`: eine Icon-Composer-Datei für macOS 26 mit den Ebenen Hintergrund und Lampe. `build.sh` übersetzt sie mit `actool` in `Assets.car`; Form, Glaskante und Schatten setzt macOS selbst.
- `Resources/AppIcon.icns`: ein fertiges Symbol als Ersatz, falls `actool` fehlt.

Nach Änderungen am Motiv: `swift tools/Erzeuge-Icon.swift && ./build.sh install`.

## Dateien

- `Sources/Model.swift`: Pfade, Homebrew, PHP-Versionen, Einstellungen (`config.json`), Ordnererkennung
- `Sources/Server.swift`: Erzeugung der Konfiguration und Steuerung der Prozesse
- `Sources/AppState.swift`: Zustand, Installation per brew, Anmeldeobjekt
- `Sources/LampeApp.swift`: Menüleiste und Fenster (SwiftUI)

## Lizenz

MIT, siehe [LICENSE](LICENSE).
