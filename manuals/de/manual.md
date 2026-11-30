# LayerPeek-Benutzerhandbuch

*Für LayerPeek 1.1 unter Windows 10/11 und macOS (Apple Silicon); Linux (x64) ab der ersten Version, die es anbietet.* · [Weitere Sprachen](../README.md)

LayerPeek überwacht Ihre Prusa-3D-Drucker über Ihr lokales Netzwerk und zeigt ihren Zustand im Infobereich von Windows
oder in der Menüleiste von macOS an. Es gibt kein Hauptfenster: Alles beginnt im Menü des Symbols. Dieses Handbuch
beschreibt beide Systeme; wo sich Windows und macOS unterscheiden, sagt der Text das oder zeigt beide Varianten.

Unter **Linux** sitzt das Symbol im Infobereich der Leiste (KDE Plasma oder GNOME mit der Erweiterung AppIndicator).
Wo Linux sich unterscheidet, sagt es der Text; Installation und Besonderheiten stehen in [2.3 Linux](#23-linux).

> [!NOTE]
> LayerPeek ist ein unabhängiges Community-Projekt und kein offizielles Produkt von Prusa Research.

## Inhalt

1. [Was Sie brauchen](#1-was-sie-brauchen)
2. [Installation](#2-installation)
3. [Erste Schritte](#3-erste-schritte)
4. [Das Symbol und sein Menü](#4-das-symbol-und-sein-menü)
5. [Kamerafenster](#5-kamerafenster)
6. [Widgets](#6-widgets)
7. [Benachrichtigungen](#7-benachrichtigungen)
8. [Aufnahme, Dashcam und Zeitraffer](#8-aufnahme-dashcam-und-zeitraffer)
9. [Erkennung von Druckfehlern (experimentell)](#9-erkennung-von-druckfehlern-experimentell)
10. [Diagnose](#10-diagnose)
11. [Einstellungen im Überblick](#11-einstellungen-im-überblick)
12. [Updates](#12-updates)
13. [Wo Ihre Daten gespeichert werden](#13-wo-ihre-daten-gespeichert-werden)
14. [Zugriff auf PrusaLink absichern](#14-zugriff-auf-prusalink-absichern)
15. [Fehlerbehebung](#15-fehlerbehebung)
16. [Deinstallation](#16-deinstallation)

## 1. Was Sie brauchen

- **Einen Prusa-Drucker mit Buddy-Firmware 6.x und PrusaLink**: CORE One (getestet), MK4/MK4S, MK3.9/MK3.9S,
  MK3.5/MK3.5S, XL und MINI/MINI+. Der Original Prusa MK3/MK3S hat kein eingebautes PrusaLink und wird nicht
  unterstützt.
- **Einen Computer im selben lokalen Netzwerk** wie der Drucker:
  - Windows 10 oder 11 (x64), Windows 11 (ARM64),
  - macOS 14 oder neuer auf Apple Silicon (M1 oder neuer).
  - Linux (x64) mit KDE Plasma 5.27 oder neuer oder GNOME mit der Erweiterung AppIndicator: Ubuntu und Kubuntu 24.04
    und 26.04 LTS und die neueste Ubuntu-Version, Debian stable, Arch Linux und CachyOS. Andere Distributionen, deren
    Arbeitsumgebung Symbole im Infobereich (StatusNotifierItem) anzeigt, können funktionieren, sind aber nicht getestet;
    Ubuntu 22.04 und Fedora werden nicht unterstützt.
- **Eine Kamera (optional):** jede Kamera mit einem **RTSP-H.264**-Stream, die Ihr Computer erreichen kann, zum Beispiel
  die Prusa-Kamera Buddy3D. Auch ohne Kamera haben Sie das Symbol, die Benachrichtigungen und die Diagnose.

LayerPeek funktioniert nur in Ihrem lokalen Netzwerk. Es nutzt weder Prusa Connect noch einen anderen Clouddienst.
Unterwegs erreichen Sie die Drucker über ein VPN in Ihr Heimnetzwerk.

Bisher ist nur der CORE One getestet. Haben Sie ein anderes Modell? Bitte senden Sie einen kurzen [Kompatibilitätsbericht](https://github.com/pfoltynek/LayerPeek/issues/new?template=printer_compatibility.yml) (Formular auf Englisch); ein Durchlauf unter Windows oder macOS genügt.

## 2. Installation

Laden Sie die neueste Version von der Seite [Releases](https://github.com/pfoltynek/LayerPeek/releases) herunter.

> [!IMPORTANT]
> Updates innerhalb von 1.x behalten Ihre Einstellungen bei; Einstellungsdateien älterer Versionen werden immer
> geladen. Die Builds sind weder von Microsoft signiert noch von Apple notariell beglaubigt. Ihr System warnt Sie
> deshalb beim ersten Start; die folgenden Schritte zeigen, wie Sie daran vorbeikommen.

### 2.1 Windows

Sie haben die Wahl zwischen zwei Paketen:

| Paket | Was es tut |
|---|---|
| **Installationsprogramm** `LayerPeek-X.Y.Z-win-x64-Setup.exe` / `LayerPeek-X.Y.Z-win-arm64-Setup.exe` (empfohlen) | Installiert LayerPeek nur für Ihren Benutzer, ohne Administratorrechte, nach `%LOCALAPPDATA%\LayerPeek`, fügt es dem Startmenü hinzu, startet es nach Ihrer Anmeldung und kann sich selbst aktualisieren. |
| **ZIP** `LayerPeek-X.Y.Z-win-x64.zip` / `LayerPeek-X.Y.Z-win-arm64.zip` | Entpacken Sie es an einen beliebigen Ort und starten Sie `LayerPeek.exe`. Es startet nicht nach der Anmeldung und aktualisiert sich nicht selbst (stattdessen öffnet es die Release-Seite). |

Jedes Paket gibt es für Windows auf **x64** (`win-x64`, Prozessoren von Intel und AMD) und für Windows on **ARM64**
(`win-arm64`, zum Beispiel Laptops mit Snapdragon). Welches Sie brauchen, zeigt **Einstellungen → System → Info** unter
**Systemtyp**: *x64* bedeutet die Dateien `win-x64`, *ARM* die Dateien `win-arm64`. Von einer installierten x64-Version
wechseln Sie von Hand zur ARM64-Version: Deinstallieren Sie die x64-Version (**Einstellungen → Apps → Installierte Apps
→ LayerPeek → Deinstallieren**) und installieren Sie dann die ARM64-Version. Ihre Einstellungen und Passwörter bleiben
erhalten; eine Installation wechselt ihre Architektur nie von selbst.

Beim ersten Start zeigt Windows SmartScreen **„Der Computer wurde durch Windows geschützt“** (*Windows protected your
PC*) mit einem *unbekannten Herausgeber*. Klicken Sie auf **Weitere Informationen** und dann auf **Trotzdem ausführen**.

### 2.2 macOS

| Paket | Was es tut |
|---|---|
| **Disk-Image** `LayerPeek-X.Y.Z-osx-arm64.dmg` (empfohlen) | Öffnen Sie es und ziehen Sie **LayerPeek** in den Ordner **Programme**. |
| **Archiv** `LayerPeek-X.Y.Z-osx-arm64.tar.gz` | Enthält `LayerPeek.app`; entpacken Sie es und verschieben Sie die App in den Ordner **Programme**. |

Starten Sie LayerPeek immer aus dem Ordner **Programme**, nicht direkt aus dem Disk-Image oder dem Ordner „Downloads“:
Nur dort kann es bei der Anmeldung starten und sich selbst aktualisieren.

Beim ersten Start blockiert Gatekeeper die App (*„Apple konnte nicht überprüfen …“*):

1. Klicken Sie auf **Fertig**.
2. Öffnen Sie **Systemeinstellungen → Datenschutz & Sicherheit**, scrollen Sie nach unten und klicken Sie neben der
   Meldung zu LayerPeek auf **Dennoch öffnen**.
3. Bestätigen Sie mit Ihrem Passwort oder mit Touch ID und öffnen Sie LayerPeek erneut.

Erfahrene Benutzer können stattdessen im Terminal das Quarantäne-Attribut entfernen:
`xattr -dr com.apple.quarantine /Applications/LayerPeek.app`.

LayerPeek lebt nur in der Menüleiste. Es hat kein Symbol im Dock und erscheint nicht im App-Umschalter (⌘⇥).

### 2.3 Linux

| Paket | Was es tut |
|---|---|
| **AppImage** `LayerPeek-X.Y.Z-linux-x64.AppImage` | Eine Datei, die alles enthält: keine Installation und keine Administratorrechte. Es kann sich ins Anwendungsmenü eintragen, nach der Anmeldung starten und sich selbst aktualisieren. |

1. Speichern Sie die Datei in einem eigenen Ordner, zum Beispiel `~/Applications` (legen Sie ihn an). Lassen Sie sie
   dort: LayerPeek kann sich nur in einem Ordner selbst aktualisieren, in den Sie schreiben dürfen.
2. Erlauben Sie das Ausführen: Öffnen Sie im Dateimanager die **Eigenschaften** der Datei und erlauben Sie, sie als
   Programm auszuführen, oder im Terminal: `chmod +x ~/Applications/LayerPeek-*.AppImage`.
3. Starten Sie sie per Doppelklick oder im Terminal.

Das AppImage braucht zum Start FUSE, das meist schon installiert ist. Startet es nicht und meldet, dass FUSE fehlt,
installieren Sie das Paket `fuse3` (Ubuntu, Debian: `sudo apt install fuse3`; Arch, CachyOS: `sudo pacman -S fuse3`);
das ältere `libfuse2` wird nicht gebraucht. Ohne FUSE startet es auch so:
`~/Applications/LayerPeek-X.Y.Z-linux-x64.AppImage --appimage-extract-and-run`.

Beim ersten Start bietet das Fenster **LayerPeek einrichten** **Zum Anwendungsmenü hinzufügen (Fenster und
Benachrichtigungen erhalten dann auch das LayerPeek-Symbol)** und **Nach der Anmeldung starten** an, beides angehakt.
**Übernehmen** richtet ein, was angehakt ist, **Nicht jetzt** nichts. Das Fenster kommt nicht wieder; beides lässt sich
später in der Registerkarte **Autostart und Updates** der Einstellungen ändern. Verschieben Sie das AppImage in einen anderen
Ordner, starten Sie es einmal von dort: Der Menüeintrag und der Start nach der Anmeldung folgen ihm dann.

**Das Symbol in der Leiste.** KDE Plasma zeigt es im Infobereich; ist es hinter dem Pfeil versteckt, öffnen Sie die
Einstellungen des Infobereichs (Rechtsklick auf den Pfeil) und lassen Sie LayerPeek immer anzeigen. GNOME zeigt Symbole
im Infobereich nur mit der Erweiterung **AppIndicator**: Unter Ubuntu ist sie schon aktiv; unter Debian, Arch und
CachyOS installieren Sie das Paket `gnome-shell-extension-appindicator`, melden sich ab und wieder an und aktivieren in
der App **Erweiterungen** **AppIndicator and KStatusNotifierItem Support**. Ohne Infobereich zeigt LayerPeek das Fenster
**LayerPeek hat kein Symbol im Infobereich** mit **Handbuch öffnen** und beendet sich.

**Wayland und X11.** LayerPeek läuft standardmäßig unter Wayland (in einer X11-Sitzung unter X11). Unter Wayland platziert
die Arbeitsumgebung die Fenster: Monitor und Position des Kamerafensters aus den Einstellungen werden nicht verwendet,
und **Immer im Vordergrund** hat keine Wirkung (zur Mini-Vorschau siehe [5.2](#52-immer-im-vordergrund)). Verhalten sich
Fenster nicht richtig, schalten Sie in der Registerkarte **Allgemein** **X11 (XWayland) statt Wayland verwenden** ein; es gilt nach
einem Neustart. Startet LayerPeek unter Wayland gar nicht, starten Sie es einmal mit `--x11` (oder mit der
Umgebungsvariablen `LAYERPEEK_X11=1`) und schalten die Option ein.

**Passwörter.** LayerPeek speichert Passwörter im Schlüsselbund Ihrer Arbeitsumgebung (Secret Service: GNOME Keyring,
KWallet oder KeePassXC mit eingeschalteter Secret-Service-Integration). Läuft kein Schlüsselbund, sagen es die
Druckereinstellungen: Das Passwort gilt dann nur bis zum Beenden von LayerPeek.

## 3. Erste Schritte

### 3.1 PrusaLink am Drucker aktivieren

Öffnen Sie auf dem Display des Druckers **Einstellungen → Netzwerk → PrusaLink** (*Settings → Network → PrusaLink*).
Prüfen Sie, ob PrusaLink aktiviert ist, und notieren Sie sich:

- die **IP-Adresse** des Druckers (oder seinen Hostnamen),
- den **Benutzernamen** (Standard ist `maker`),
- das **Passwort**.

### 3.2 Drucker hinzufügen

1. Suchen Sie das Symbol von LayerPeek:
   - **Windows:** im Infobereich am rechten Ende der Taskleiste. Wenn Sie es nicht sehen, klicken Sie auf den Pfeil
     **`^`** (ausgeblendete Symbole) und ziehen Sie das Symbol auf die Taskleiste, damit es sichtbar bleibt.
   - **macOS:** in der Menüleiste oben am Bildschirm.
2. Öffnen Sie das Menü des Symbols (**Windows:** Rechtsklick auf das Symbol, **macOS:** Klick darauf) und wählen Sie
   **Drucker hinzufügen…**. Das Fenster **Einstellungen** öffnet sich auf der Registerkarte **Drucker**.
3. Füllen Sie aus:
   - **Linux:** im Infobereich der Leiste (fehlt es, siehe [2.3](#23-linux)).
   - **Name:** ein beliebiger Name, z. B. `CORE One`.
   - **Adresse:** eine IP-Adresse oder ein Hostname, z. B. `192.168.1.20` oder `http://prusa-mk4.local`.
   - **Benutzername** und **Passwort:** die Werte vom Drucker.
4. Klicken Sie auf **Verbindung testen**. Bei einer funktionierenden Verbindung werden der Modellcode und die
   Firmwareversion angezeigt.
5. Klicken Sie auf **Speichern**.

<p align="center">
  <img src="../../docs/images/de/settings-printers.png" alt="Einstellungen, Registerkarte „Drucker“ mit drei Druckern" width="620">
</p>

Das Symbol zeigt sofort den Zustand des Druckers an. Weitere Drucker fügen Sie genauso hinzu: **Drucker hinzufügen** auf
der Registerkarte **Drucker**.

**macOS 15 und neuer:** Bei der ersten Verbindung zu einem Drucker oder einer Kamera fragt macOS nach dem Zugriff auf das
**lokale Netzwerk**. Klicken Sie auf **Erlauben**. Wenn Sie den Zugriff abgelehnt haben, lesen Sie unter
[Fehlerbehebung](#15-fehlerbehebung) nach.

Das Passwort wird in der **Windows-Anmeldeinformationsverwaltung** oder im **macOS-Schlüsselbund** gespeichert, niemals
in der Einstellungsdatei. Wenn Sie einen Drucker später bearbeiten, zeigt das Passwortfeld **Unverändert**; lassen Sie es
leer, um das gespeicherte Passwort zu behalten.

Unter Linux kommt das Passwort in den Schlüsselbund Ihrer Arbeitsumgebung (Secret Service, siehe [2.3](#23-linux)).

**Warnung unter der Adresse:** Eine `http://`-Adresse, die außerhalb des lokalen Netzwerks liegen kann (eine öffentliche
IP-Adresse oder ein anderer Hostname als ein Name ohne Punkt oder mit der Endung `.local`, `.lan` oder `.home.arpa`),
zeigt statt des Hinweises eine Warnung. PrusaLink meldet sich unverschlüsselt an, das Passwort könnte also unterwegs
abgefangen werden. Speichern ist trotzdem möglich. Nutzen Sie besser `https://` über einen Reverse Proxy oder ein VPN.
**Weitere Informationen** neben der Warnung öffnet das Kapitel [Zugriff auf PrusaLink
absichern](#14-zugriff-auf-prusalink-absichern).

### 3.3 Kamera hinzufügen (optional)

1. Wählen Sie in **Einstellungen → Drucker** den Drucker aus und öffnen Sie seinen Unterreiter **Kamera**.
2. Schalten Sie **Kamera verwenden (Eintrag „Kamera anzeigen“ im Menü des Infobereichs)** ein.
3. Geben Sie die **Adresse des RTSP-Streams** ein, z. B. `rtsp://192.168.1.21/live` für die Kamera Buddy3D (der
   Standardport ist 554). Schreiben Sie keinen Benutzernamen und kein Passwort in die Adresse.
4. Klicken Sie auf **Kamera testen**. Eine funktionierende Kamera zeigt ein Standbild und ihre Auflösung.
5. Klicken Sie auf **Speichern** und wählen Sie im Untermenü des Druckers **Kamera anzeigen**.

Wie bei der Druckeradresse zeigt auch eine Kameraadresse, die außerhalb des lokalen Netzwerks liegen kann, eine Warnung:
RTSP ist nicht verschlüsselt, das Kamerabild könnte also unterwegs abgefangen werden. Speichern ist trotzdem möglich;
nutzen Sie besser ein VPN. Derselbe Link daneben öffnet das Kapitel [Zugriff auf PrusaLink
absichern](#14-zugriff-auf-prusalink-absichern).

### 3.4 Bild des Druckers

Die Druckerliste zeigt zu jedem Drucker ein Bild, das automatisch nach seinem Modell ausgewählt wird. Klicken Sie auf das
Bild, um ein anderes Modell, eine allgemeine Illustration oder ein eigenes Bild (PNG, JPG) zu wählen.

## 4. Das Symbol und sein Menü

### 4.1 Was das Symbol zeigt

Das Symbol zeigt den wichtigsten Zustand all Ihrer Drucker:

| Zustand | Bedeutung |
|---|---|
| **Bereit** | der Drucker ist untätig |
| **Druckt** | das Symbol füllt sich mit dem Fortschritt des Drucks |
| **Pausiert** | der Druck ist angehalten |
| **Fertig** / **Gestoppt** | der Druck ist beendet |
| **Eingriff erforderlich** | der Drucker wartet auf Sie (z. B. ein Filamentwechsel oder eine Abfrage auf seinem Display) |
| **Fehler** | der Drucker meldet einen Fehler |
| **Offline** | der Drucker ist nicht erreichbar |
| **Ungültige Anmeldedaten** | der Drucker hat den Benutzernamen oder das Passwort abgelehnt |

Bewegen Sie die Maus über das Symbol, um die Details im Tooltip zu sehen: den Fortschritt, die Restzeit und den
Dateinamen. Während die Kamera eines Druckers aufgenommen wird, steht im Tooltip **Aufnahme läuft**.

### 4.2 Das Menü

- **Windows:** Rechtsklick auf das Symbol.
- **macOS:** Klick auf das Symbol in der Menüleiste.
- **Linux:** Klicken Sie je nach Arbeitsumgebung mit der linken oder rechten Maustaste auf das Symbol.

Das Menü enthält:

- **Ein Untermenü pro Drucker**, dessen Kopfzeile Namen, Zustand und Fortschritt des Druckers zeigt, mit:
  - **Kamera anzeigen** / **Kamera ausblenden** und, solange das Fenster offen ist, **Kamera in den Vordergrund holen**,
  - **Aufnahme starten** / **Aufnahme beenden**, **Letzte Aufnahme abspielen**, **Ordner mit Aufnahmen öffnen**,
  - **Letzte 2 Min. speichern** (wenn die Dashcam eingeschaltet ist, siehe [8.3](#83-dashcam-die-letzten-minuten)),
  - den Einträgen für den Zeitraffer (experimentell, siehe [8.4](#84-zeitraffer-experimentell)),
  - **PrusaLink öffnen**: öffnet die PrusaLink-Weboberfläche des Druckers in Ihrem Browser, bereits angemeldet. Ihr
    Passwort wird dabei nie an den Browser übergeben.
- **Diagnose…** (siehe [10](#10-diagnose))
- **Einstellungen…**
- **Neue Version X.Y.Z verfügbar** (nur wenn ein Update verfügbar ist, siehe [12](#12-updates))
- **Benutzerhandbuch**: öffnet dieses Handbuch
- **Über**
- **Beenden**

Bevor Sie den ersten Drucker hinzufügen, bietet das Menü statt der Untermenüs der Drucker **Drucker hinzufügen…** an.

## 5. Kamerafenster

<p align="center">
  <img src="../../docs/images/de/camera-window.jpg" alt="Kamerafenster während eines Drucks mit den Widgets Status, Druckname, Zeiten und Temperaturen" width="860">
</p>

Sie öffnen es mit **Kamera anzeigen** im Untermenü des Druckers. Das Fenster zeigt das Live-Bild der Kamera mit
[Widgets](#6-widgets) darüber. Die Schaltflächen im Fenster erscheinen, wenn Sie die Maus darüber bewegen.

### 5.1 Drei Modi

| Modus | Wie Sie umschalten | Wofür er gedacht ist |
|---|---|---|
| **Normales Fenster** | Schaltfläche im Fenster oder Doppelklick in der Mini-Vorschau | ein richtiger Blick, beliebige Größe, beliebiger Bildschirm |
| **Mini-Vorschau** | Schaltfläche **Kleine Vorschau, immer im Vordergrund** | ein kleines Fenster, das den ganzen Tag über anderen Fenstern bleibt |
| **Vollbild** | **Windows, Linux:** F11 · **macOS:** ⌃⌘F · oder Doppelklick auf das Bild; mit **Esc** geht es zurück | der ganze Bildschirm |

Die Mini-Vorschau hat unter dem Bild eine Infoleiste (Fortschritt, Restzeit, Fertigstellungszeit). Zwei Schaltflächen
klappen weitere Zeilen aus: den **Drucknamen** und das **Temperaturdiagramm**. Was die Leiste zeigt, stellen Sie im
Unterreiter **Kamerafenster** des Druckers ein (siehe [11.1](#111-drucker)).

Um die CPU zu schonen, zeigt die Mini-Vorschau standardmäßig höchstens 15 Bilder pro Sekunde, was für das kleine Bild
reicht; das normale Fenster und das Vollbild zeigen jedes Bild der Kamera. Die Grenze stellen Sie im Reiter **Kamera**
der Einstellungen ein (siehe [11.6](#116-kamera)).

Oben links im Bild zeigt die Mini-Vorschau, wie viele Bilder pro Sekunde sie tatsächlich anzeigt, und die eingestellte
Grenze, z. B. „14 / 15 fps“ (bei **Flüssig** „24 fps / ohne Limit“). Wo die Fensterschaltflächen den Platz brauchen,
blendet sie die Anzeige aus, bis die Schaltflächen wieder verschwinden; abschalten lässt sie sich im Reiter **Kamera**.

Das Fenster nimmt außerdem keine Bilder an, solange es niemand sieht: wenn es minimiert ist, solange der Computer
gesperrt oder der Bildschirm aus ist, unter Windows auch, solange das Fenster auf einem anderen virtuellen Desktop liegt
(ein Fenster, das nur von anderen Fenstern verdeckt ist, läuft weiter), und unter macOS, solange nichts davon zu sehen
ist, etwa wenn es ganz von anderen Fenstern verdeckt ist oder auf einem anderen Schreibtisch liegt (nach etwa zwei
Sekunden). Kurz nach Ihrer Rückkehr kommt das Bild ab dem nächsten Schlüsselbild der Kamera zurück. Aufnahme, Dashcam,
Zeitraffer und die Erkennung von Druckfehlern laufen währenddessen weiter.

<p align="center">
  <img src="../../docs/images/de/camera-mini.jpg" alt="Mini-Vorschau mit der Infoleiste, der Zeile mit dem Drucknamen und der Zeile mit dem Temperaturdiagramm" width="400">
</p>

### 5.2 Immer im Vordergrund

Die Pinnadel-Schaltfläche im Fenster zeigt, ob das Fenster über anderen Fenstern bleibt, und schaltet das mit einem Klick
um. Dieselbe Option finden Sie im Kontextmenü des Fensters (**Immer im Vordergrund**).

**Linux unter Wayland:** Die Schaltfläche wirkt dort nicht, die Arbeitsumgebung entscheidet. Unter **KDE Plasma** hält
eine Fensterregel die Mini-Vorschau im Vordergrund (Bezeichnungen der englischen Oberfläche):

1. Drücken Sie in der Mini-Vorschau **Alt+F3** (Fenstermenü) und wählen Sie **More Actions → Configure Special Window
   Settings…**. Die Regel ist schon auf die Fensterklasse `LayerPeek.MiniPreview` eingestellt, die nur die Mini-Vorschau
   hat.
2. Klicken Sie auf **Add Property…**, wählen Sie **Keep above other windows** (Plasma 5: **Keep above**), stellen Sie
   **Force** und **Yes** ein und bestätigen Sie mit **OK** oder **Apply**.

Unter **GNOME** drücken Sie in der Mini-Vorschau **Alt+Leertaste** und wählen **Always on Top** (Immer im Vordergrund);
GNOME merkt sich das nicht für das nächste Mal. Unter X11 (auch mit **X11 (XWayland) statt Wayland verwenden**, siehe
[2.3](#23-linux)) funktioniert die Schaltfläche wie unter Windows.

### 5.3 Kontextmenü des Fensters

Klicken Sie mit der rechten Maustaste auf das Bild (unter macOS auch Control-Klick), um **Layout bearbeiten**, **Immer im
Vordergrund**, die Aufnahme, die Dashcam und den Zeitraffer zu erreichen.

### 5.4 Wenn die Verbindung abbricht

Das Fenster verbindet sich von selbst neu, wenn die Kamera oder das WLAN ausfällt; in der Zwischenzeit zeigt es
**Verbindung zur Kamera wird hergestellt…** oder **Kein Signal**. Der nächste Versuch folgt nach 5 Sekunden; solange die
Kamera nicht erreichbar ist, verdoppelt sich die Pause bis auf eine Minute. Das Fenster zeigt laufend ungefähr, wann der
nächste Versuch kommt; wenn Sie das Fenster öffnen, aus dem minimierten Zustand wiederherstellen oder in den
Einstellungen auf **Kamera testen** klicken, wird sofort erneut versucht. Wenn der Drucker ausgeschaltet wird, schließt
sich das Fenster und öffnet sich an derselben Stelle wieder, sobald der Drucker zurück ist. Das können Sie in
**Einstellungen → Drucker → Kamerafenster** ausschalten (**Bei ausgeschaltetem Drucker schließen, nach dem Einschalten
wieder öffnen**). Ein Fenster, das Sie selbst schließen, bleibt geschlossen.

## 6. Widgets

Widgets sind die Karten über dem Kamerabild. Jeder Drucker hat seine eigene Auswahl und Anordnung.

| Widget | Zeigt |
|---|---|
| **Status** | Name des Druckers, Zustand und Fortschritt in Prozent |
| **Zeiten** | Restzeit, wann der Druck fertig ist, Druckdauer |
| **Temperaturen** | Düse und Heizbett (Ist / Soll) mit einem Diagramm der letzten 60 Minuten |
| **Druckname** | lesbarer Dateiname mit Material, Schichthöhe und Düse; größere Größen zeigen zusätzlich die G-Code-Vorschau |
| **Abkühlung** | nach dem Druck: wie weit Düse und Heizbett abgekühlt sind und wann Sie gefahrlos ausschalten können |

Jedes Widget hat drei Größen: **S**, **M** und **L**. Hier die Temperaturen: S zeigt die Werte, M ergänzt das Diagramm,
L die Beschriftungen und den Temperaturbereich.

<p align="center">
  <img src="../../docs/images/de/widget-sizes.jpg" alt="Das Widget „Temperaturen“ in den Größen S, M und L" width="860">
</p>

### 6.1 Widgets auswählen

Wählen Sie in **Einstellungen → Widgets** oben den Drucker und haken Sie die gewünschten Widgets an. Wenn Sie ein Widget
auswählen, sehen Sie seine eigenen Einstellungen, z. B. die Abkühlschwellen von Düse und Heizbett. **Layout für alle
Drucker übernehmen** kopiert die Anordnung auf Ihre anderen Drucker. **Deckkraft des Kartenhintergrunds** hält den Text
auf einem hellen Bild lesbar (für alle Drucker).

<p align="center">
  <img src="../../docs/images/de/settings-widgets.png" alt="Einstellungen, Registerkarte „Widgets“" width="620">
</p>

### 6.2 Widgets im Kamerafenster anordnen

Klicken Sie im Kamerafenster auf **Layout bearbeiten** (oder in **Einstellungen → Widgets** auf **Layout im
Kamerafenster bearbeiten…**). Im Layoutmodus können Sie:

- ein Widget an einen der sechs Plätze **ziehen** (oben und unten, jeweils links, Mitte und rechts),
- auf ein Widget klicken, um seine Optionen zu öffnen: **Größe** (Klein, Mittel, Groß) und **Hervorheben** (zeigt den
  wichtigsten Wert in der Akzentfarbe),
- mit **Standard wiederherstellen** die Standardanordnung zurückholen, mit **Fertig** speichern.

Mit der Tastatur: Die **Leertaste** hebt ein Widget an, die **Pfeiltasten** verschieben es, **Eingabe** öffnet seine
Optionen und **Esc** verwirft die Änderungen. Wenn das Fenster zu klein ist, vergrößern Sie es zuerst.

<p align="center">
  <img src="../../docs/images/de/camera-layout-mode.jpg" alt="Layoutmodus mit den Größenoptionen des Widgets „Temperaturen“" width="860">
</p>

## 7. Benachrichtigungen

LayerPeek zeigt native Systembenachrichtigungen für diese Ereignisse (jedes lässt sich in **Einstellungen → Allgemein**
ein- oder ausschalten):

- Druck gestartet, abgeschlossen, pausiert, fortgesetzt und gestoppt,
- der Drucker erfordert einen Eingriff (auch bei einem abgelehnten Passwort), ein Fehler,
- der Drucker ist offline gegangen oder wieder online,
- **Noch N min**, damit Sie am Drucker sein können, wenn der Druck endet (**Benachrichtigen, wenn noch so viele Minuten
  Druckzeit verbleiben**, 0 = aus),
- **Drucker abgekühlt**: Düse und Heizbett liegen unter den Schwellen des Widgets **Abkühlung**, und Sie können den
  Drucker gefahrlos ausschalten.

**Ton** kann aus sein, nur bei wichtigen Benachrichtigungen erklingen oder bei allen Benachrichtigungen.
**Testbenachrichtigung senden** zeigt ein Beispiel, damit Sie prüfen können, ob die Benachrichtigungen bei Ihnen
ankommen.

- **Windows:** Wenn die Benachrichtigungen für LayerPeek in **Einstellungen → System → Benachrichtigungen** ausgeschaltet
  sind, weisen die Einstellungen von LayerPeek darauf hin und bieten **Benachrichtigungseinstellungen öffnen** an. Prüfen
  Sie auch **Nicht stören**.
- **macOS:** Die erste Benachrichtigung fragt nach der Erlaubnis; klicken Sie auf **Erlauben**. Wenn die
  Benachrichtigungen in **Systemeinstellungen → Mitteilungen** ausgeschaltet sind, bieten die Einstellungen von LayerPeek
  **Mitteilungen öffnen** an. Prüfen Sie auch **Fokus**.
- **Linux:** Benachrichtigungen gehen an den Benachrichtigungsdienst der Arbeitsumgebung. LayerPeek sieht nicht, ob Sie
  sie dort ausgeschaltet haben, daher zeigen seine Einstellungen keine Warnung. Schlägt **Testbenachrichtigung senden**
  fehl, läuft kein Benachrichtigungsdienst (eine minimale Arbeitsumgebung braucht vielleicht einen wie `dunst` oder
  `mako`). Prüfen Sie auch **Nicht stören**.

Ein Klick auf eine Druckerbenachrichtigung öffnet die PrusaLink-Weboberfläche des Druckers. Ein Druckfehler-Alarm öffnet
das Kamerafenster, eine fehlgeschlagene Aufnahme den Tab **Aufnahme** der Einstellungen und eine fertige
Zeitraffer-Umwandlung den Ordner mit den Aufnahmen.

## 8. Aufnahme, Dashcam und Zeitraffer

Alle Aufnahmen bleiben auf Ihrer Festplatte. Standardmäßig landen sie im Ordner **Videos** (Windows) bzw. **Filme**
(macOS) unter `LayerPeek`, mit einem Unterordner pro Drucker, benannt nach Uhrzeit und Druck. Das Video wird ohne
Neukodierung als MP4 gespeichert und kostet daher kaum Rechenleistung.

Unter Linux landen sie in Ihrem Videos-Ordner (dem XDG-Ordner `VIDEOS`, meist `~/Videos`) unter `LayerPeek`.

<p align="center">
  <img src="../../docs/images/de/camera-recording.jpg" alt="Oberer Rand des Kamerafensters mit den Anzeigen TL und REC" width="860">
</p>

Während die Kamera aufgenommen wird, zeigt das Kamerafenster ein rotes **REC**; während ein Zeitraffer entsteht, ein
bernsteinfarbenes **TL**.

### 8.1 Von Hand aufnehmen

**Aufnahme starten** / **Aufnahme beenden** im Untermenü des Druckers oder die Aufnahme-Schaltfläche im Kamerafenster.
**Letzte Aufnahme abspielen** und **Ordner mit Aufnahmen öffnen** finden Sie im Untermenü des Druckers.

### 8.2 Jeden Druck aufnehmen

Schalten Sie im Unterreiter **Kamera** des Druckers **Drucke automatisch aufnehmen** ein. Jeder Druck wird von seinem
Beginn bis eine Minute nach seinem Ende aufgenommen, auch ohne geöffnetes Kamerafenster.

<p align="center">
  <img src="../../docs/images/de/settings-camera.png" alt="Einstellungen, Unterreiter „Kamera“ eines Druckers mit automatischer Aufnahme, Dashcam und Zeitraffer" width="620">
</p>

### 8.3 Dashcam: die letzten Minuten

Schalten Sie im Unterreiter **Kamera** des Druckers **Letzte Minuten behalten (Dashcam)** ein. Während eines Drucks hält
LayerPeek die letzten 2 Minuten der Kamera im Arbeitsspeicher (etwa 8 MB pro Minute und Drucker); auf die Festplatte
wird erst etwas geschrieben, wenn gespeichert wird. Die letzten Minuten werden zusammen mit 30 Sekunden nach dem
Ereignis gespeichert:

- automatisch bei einem Druckfehler, wenn der Drucker einen Eingriff erfordert, wenn der Druck gestoppt wird und wenn die
  Erkennung von Druckfehlern Alarm schlägt (jedes davon lässt sich auf der Registerkarte **Aufnahme** ausschalten),
- von Hand mit **Letzte 2 Min. speichern** im Untermenü des Druckers oder im Kontextmenü des Kamerafensters.

Die Länge (1–10 Minuten) stellen Sie auf der Registerkarte **Aufnahme** ein.

### 8.4 Zeitraffer (experimentell)

Ein Zeitraffer ist ein kurzes Video des ganzen Drucks: standardmäßig ein Bild alle 30 Sekunden, keines während der Druck
pausiert, abgespielt mit 30 Bildern pro Sekunde. Er wird als `…_timelapse.mp4` neben den Aufnahmen gespeichert.

- **Von Hand:** **Zeitraffer starten (experimentell)** / **Zeitraffer beenden (experimentell)** im Untermenü des Druckers
  oder die Stoppuhr-Schaltfläche im Kamerafenster. **Letzten Zeitraffer abspielen** finden Sie im Untermenü.
- **Jeder Druck:** **Zeitraffer von Drucken aufnehmen** im Unterreiter **Kamera** des Druckers.
- **Intervall:** auf der Registerkarte **Aufnahme**, 5–600 Sekunden, oder Sie wechseln zu **Jede N. Schicht
  (geschätzt)**: ein Bild, wenn eine neue Schicht beginnt. PrusaLink meldet keine Schichten, daher schätzt LayerPeek sie
  aus der Höhe der Z-Achse.
- **Zeitraffer aus Aufnahme erstellen… (experimentell)** erstellt einen Zeitraffer aus einer vorhandenen Aufnahme von
  LayerPeek.
- **Zeitraffer als JPEG exportieren… (experimentell)** speichert die Bilder eines Zeitraffers als nummerierte
  JPEG-Dateien, z. B. für Ihren eigenen Videoschnitt.

Beide Umwandlungen zeigen ihren Fortschritt im Menüeintrag, wo Sie sie auch abbrechen können, und eine Benachrichtigung
meldet, wenn sie fertig sind.

### 8.5 Ordner und Größengrenze

Auf der Registerkarte **Aufnahme** können Sie den **Ordner für Aufnahmen** und die **Größengrenze aller Aufnahmen (GB)**
ändern (standardmäßig 50 GB). Oberhalb der Grenze werden die ältesten Aufnahmen gelöscht; bei weniger als 5 GB freiem
Speicher auf dem Laufwerk stoppt die Aufnahme. Eine fehlgeschlagene Aufnahme meldet eine Benachrichtigung.

<p align="center">
  <img src="../../docs/images/de/settings-recording.png" alt="Einstellungen, Registerkarte „Aufnahme“" width="620">
</p>

## 9. Erkennung von Druckfehlern (experimentell)

LayerPeek kann einen Druck über die Kamera beobachten und Sie warnen, wenn auf dem Druckbett etwas schiefgeht. Das läuft
nur auf Ihrem Computer; das Kamerabild verlässt ihn nie.

<p align="center">
  <img src="../../docs/images/de/settings-detection.jpg" alt="Einstellungen, Unterreiter „Erkennung“ mit dem Bereich des Druckbetts über dem Kamerabild" width="620">
</p>

### 9.1 Einschalten

Die Erkennung ist standardmäßig aus und muss an zwei Stellen eingeschaltet werden:

1. **Druckfehler im Kamerabild suchen** auf der Registerkarte **Aufnahme** (für alle Drucker),
2. **Drucke dieses Druckers mit der Kamera überwachen** im Unterreiter **Erkennung** des Druckers.

Die Kamera des Druckers muss eingeschaltet sein. Die Erkennung läuft nur während des Drucks und bei eingeschalteter
Kammerbeleuchtung, auch ohne geöffnetes Kamerafenster.

### 9.2 Bereich des Druckbetts

Der **Bereich des Druckbetts** ist der Teil des Bildes, der beobachtet wird. Ziehen Sie mit der Maus ein neues Rechteck
auf, verschieben Sie es oder ändern Sie seine Größe an einer Ecke, oder verwenden Sie die Pfeiltasten (Umschalt +
Pfeiltasten ändern die Größe). **Ganzes Bild** beobachtet das ganze Bild, **Bild laden** holt ein neues Bild von der
Kamera, und bei einem CORE One stellt **Standard für Core One** dessen Voreinstellung wieder her.

### 9.3 Detektoren

- **Veränderung auf dem Druckbett** bemerkt ein Teil, das verschwunden ist oder sich verschoben hat, und neues Material
  auf dem Druckbett (Spaghetti, ein abgerissenes Teil). **Dunkles Filament** hilft bei schwarzem oder sehr dunklem
  Filament, allerdings mit mehr Fehlalarmen.
- **Drucken ins Leere** (standardmäßig aus, nur für Drucker, deren Druckbett sich beim Drucken nach unten bewegt: CORE
  One, CORE One L, XL) bemerkt, dass der Drucker weiterdruckt, aber nichts mehr wächst, z. B. wenn das Filament
  ausgegangen ist.

**Empfindlichkeit** (0–100, standardmäßig 50): Höher bedeutet mehr Alarme, auch Fehlalarme; niedriger bedeutet weniger
Alarme, aber ein Fehler kann übersehen werden.

### 9.4 Der Alarm

Der Alarm ist eine Benachrichtigung **Möglicher Druckfehler – …** mit einem Kamerabild. Ein Klick darauf öffnet das
Kamerafenster. Die Schaltfläche **Fehlalarm** legt einen lokalen Eintrag zur Feinabstimmung an; nichts verlässt Ihren
Computer. Auf der Registerkarte **Aufnahme** stellen Sie ein, wie oft der Alarm wiederholt wird, ob von jedem Alarm ein
Bild gespeichert wird und wie oft die Kamera geprüft wird (2–5 Sekunden).

> [!WARNING]
> Die Erkennung bemerkt weder die Qualität der ersten Schicht noch Probleme an der Düse oder Fehler im Inneren des
> Teils. Sie kann einen Fehler übersehen oder einen Fehlalarm auslösen. Verlassen Sie sich bei einem unbeaufsichtigten
> Druck nicht auf sie als einzige Absicherung.

## 10. Diagnose

**Diagnose…** im Menü des Symbols (wählen Sie oben im Fenster den Drucker) zeigt das Druckermodell und die Firmware, den
aktuellen Zustand, die Temperaturen von Düse und Heizbett (Ist und Soll), die Lüfter, die Druckgeschwindigkeit, den Fluss
und die Z-Höhe sowie ein Temperaturdiagramm der letzten 30 Minuten, 2 Stunden oder 24 Stunden. Der Verlauf wird nur im
Arbeitsspeicher gehalten und beginnt mit dem Start von LayerPeek.

<p align="center">
  <img src="../../docs/images/de/diagnostics.png" alt="Diagnosefenster mit dem Temperaturverlauf" width="620">
</p>

## 11. Einstellungen im Überblick

Öffnen Sie **Einstellungen…** im Menü des Symbols. Änderungen gelten nach **Speichern**; **Abbrechen** verwirft sie.

### 11.1 Drucker

Die Liste der Drucker mit **Drucker hinzufügen** und **Entfernen**. Jeder Drucker hat Unterreiter:

- **Drucker:** Name, Adresse, Benutzername, Passwort, **Verbindung testen**.
- **Kamera:** die RTSP-Adresse, **Kamera testen**, automatische Aufnahme, Dashcam und Zeitraffer von Drucken.
- **Kamerafenster:** **Öffnen als** (wie beim letzten Mal, normales Fenster, Mini-Vorschau, Vollbild), der Bildschirm,
  Größe, Position und **Immer im Vordergrund** für das normale Fenster und die Mini-Vorschau, **Letzte Position und Größe
  merken**, **Bei ausgeschaltetem Drucker schließen, nach dem Einschalten wieder öffnen** und was die Infoleiste der
  Mini-Vorschau zeigt.
- **Erkennung:** die Erkennung von Druckfehlern für diesen Drucker (siehe
  [9](#9-erkennung-von-druckfehlern-experimentell)).

### 11.2 Widgets

Die Widgets jedes Druckers, ihre Einstellungen und die Deckkraft der Karten (siehe [6](#6-widgets)).

### 11.3 Aufnahme

Ordner und Größengrenze der Aufnahmen, die Dashcam, der Zeitraffer und die Erkennung von Druckfehlern (siehe
[8](#8-aufnahme-dashcam-und-zeitraffer) und [9](#9-erkennung-von-druckfehlern-experimentell)). Experimentelle Funktionen
tragen das Abzeichen **Experimentell**.

### 11.4 Allgemein

- **Benachrichtigungen:** welche Ereignisse, **Ton**, die Erinnerung „Noch N Minuten“, **Testbenachrichtigung senden**.
- **Abfrageintervall (Sekunden):** wie oft die Drucker nach ihrem Zustand gefragt werden.
- **Sprache:** **Systemsprache** oder eine von Čeština, Deutsch, English, Español, Français, Italiano, Polski,
  Slovenčina. Sie ändert nur die Texte; Zahlen, Datum und Uhrzeit richten sich nach den Regionaleinstellungen Ihres
  Systems.
- **Ausführliche Protokollierung (Debug):** Schalten Sie sie nur ein, wenn Sie bei der Fehlersuche darum gebeten werden.
- **X11 (XWayland) statt Wayland verwenden** (nur Linux): siehe [2.3](#23-linux).

### 11.5 Autostart und Updates

- **Windows:** **Nach der Anmeldung bei Windows starten**. Standardmäßig ein; nur in der installierten Version verfügbar,
  nicht in der ZIP-Version.
- **macOS:** **Bei der Anmeldung öffnen**. Standardmäßig aus; nur verfügbar, wenn LayerPeek im Ordner „Programme“ liegt.
  Wenn Sie LayerPeek in **Systemeinstellungen → Allgemein → Anmeldeobjekte & Erweiterungen** ausgeschaltet haben, können
  nur Sie es dort wieder erlauben; die Schaltfläche **Systemeinstellungen öffnen** bringt Sie dorthin.
- **Linux:** **Nach der Anmeldung starten** und der Abschnitt **Anwendungsmenü** (**Zum Menü hinzufügen**, **Aus dem
  Menü entfernen**). Beides funktioniert nur, wenn LayerPeek aus seiner AppImage-Datei läuft. Auch **Deinstallieren…**
  ist hier (siehe [16](#16-deinstallation)).
- **Automatisch nach Updates suchen**, **Vorabversionen anbieten** und **Jetzt prüfen** (siehe [12](#12-updates)).

### 11.6 Kamera

Einstellungen für alle Kameras (die Kamera eines Druckers richten Sie in seinem Unterreiter **Kamera** ein, siehe
[11.1](#111-drucker)).

- **Bildrate der Mini-Vorschau:** wie viele Bilder pro Sekunde die Mini-Vorschau zeigt. **Sparsam** (10 fps),
  **Ausgewogen** (15 fps, Standard) oder **Flüssig** (jedes Bild der Kamera); mit dem Schieberegler stellen Sie eine
  andere Grenze von 1 bis 30 fps ein (**Benutzerdefiniert**). Weniger Bilder bedeuten weniger CPU-Last und weniger
  kopierte Bilddaten; die Kamera wird weiter vollständig gelesen, Aufnahmen, Zeitraffer und Druckfehlererkennung ändern
  sich nicht. Das normale Fenster und das Vollbild zeigen immer jedes Bild. Die Änderung gilt für eine offene
  Mini-Vorschau nach **Speichern**.
- **Bildrate in der Mini-Vorschau anzeigen:** die Anzeige der tatsächlichen und der eingestellten Bildrate oben links im
  Bild der Mini-Vorschau; standardmäßig an. Die Änderung gilt für eine offene Mini-Vorschau nach **Speichern**.
- **Hardware-Dekodierung:** **Automatisch** (Standard) lässt die Grafikhardware das Video des Kamerafensters und der
  Mini-Vorschau dekodieren, wenn möglich, sonst dekodiert der Prozessor; das senkt die CPU-Last. **Aus** dekodiert immer
  mit dem Prozessor: weniger Speicher und kein Systemdecoder, aber eine höhere CPU-Last. Wählen Sie **Aus**, wenn das
  Kamerabild beschädigt oder schwarz ist, nach Problemen mit dem Grafiktreiber oder um Speicher zu sparen. Unter Windows
  dekodiert vorerst auch **Automatisch** mit dem Prozessor. Kameratest und Druckfehlererkennung nutzen immer den
  Prozessor. Die Änderung gilt nach **Speichern**; ein offenes Kamerafenster wechselt ab dem nächsten Schlüsselbild der
  Kamera (meist innerhalb weniger Sekunden), ohne neue Verbindung.
  Unter Linux dekodiert auch **Automatisch** auf dem Prozessor.

## 12. Updates

Kurz nach dem Start und dann einmal täglich fragt LayerPeek bei GitHub nach, ob eine neue Version erschienen ist (das
können Sie ausschalten). Eine neue Version erscheint als **Neue Version X.Y.Z verfügbar** im Menü des Symbols und einmal
als Benachrichtigung.

- **Windows, installierte Version:** Der Menüeintrag lädt das Update herunter, beendet LayerPeek und startet die neue
  Version.
- **Windows, ZIP-Version:** Der Menüeintrag öffnet die Release-Seite; laden Sie das neue ZIP von Hand herunter.
- **Windows, mit winget installiert:** Verwenden Sie auch hier den Menüeintrag. `winget upgrade` (auch im Rahmen von
  `winget upgrade --all`) funktioniert ebenfalls, beendet ein laufendes LayerPeek aber abrupt, startet es nicht wieder
  (starten Sie es über das Startmenü) und löscht die Protokolldateien in `%LOCALAPPDATA%\LayerPeek\logs`.
- **macOS:** Der Menüeintrag lädt das Update herunter und startet LayerPeek neu, aber nur, wenn die App im Ordner
  **Programme** liegt (nicht im Disk-Image oder in „Downloads“).
- **Linux:** Der Menüeintrag lädt das Update nach `/var/tmp`, ersetzt die AppImage-Datei und startet die neue Version,
  aber nur, wenn das AppImage in einem Ordner liegt, in den Sie schreiben dürfen. Sonst bittet die Registerkarte **Autostart
  und Updates** darum, es zu verschieben, zum Beispiel nach `~/Applications`, und der Menüeintrag öffnet die
  Release-Seite.

Ihre Einstellungen und Passwörter bleiben erhalten.

**Update abgelehnt:** Die installierte Version nimmt ein Update nur an, wenn seine Signatur überprüft werden kann. Wenn
das nicht geht, installiert LayerPeek nichts: Es zeigt eine Benachrichtigung (einmal pro angebotener Version; ein Klick
öffnet die Einstellungen) und einen Fehler auf dem Tab **Autostart und Updates**, und das Menü des Symbols zeigt statt
der neuen Version **Update abgelehnt…** (die Benachrichtigung über die neue Version wird entfernt). Das bleibt so, bis
eine spätere Prüfung gelingt: Dann wird die neue Version wieder angeboten und ihre Benachrichtigung noch einmal
angezeigt. Installieren Sie diese Version nicht manuell, das Release selbst könnte manipuliert sein: Warten Sie auf die
nächste Version oder verfolgen Sie die Ankündigungen des Projekts.

## 13. Wo Ihre Daten gespeichert werden

| Was | Windows | macOS |
|---|---|---|
| Einstellungen | `%APPDATA%\LayerPeek\settings.json` | `~/Library/Application Support/LayerPeek/settings.json` |
| Passwörter | Windows-Anmeldeinformationsverwaltung | Schlüsselbund „Anmeldung“ (login) |
| Protokolle | `%LOCALAPPDATA%\LayerPeek\logs` | `~/Library/Logs/LayerPeek` |
| Aufnahmen | `Videos\LayerPeek` | `Movies/LayerPeek` (im Finder „Filme“) |

Unter Linux (die XDG-Ordner; die Variablen `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME` und `XDG_CACHE_HOME`
verlegen sie):

| Was | Linux |
|---|---|
| Einstellungen | `~/.config/LayerPeek/settings.json` |
| Weitere Daten (z. B. Druckerbilder) | `~/.local/share/LayerPeek` |
| Passwörter | der Schlüsselbund (Secret Service), Einträge `LayerPeek/…` |
| Protokolle | `~/.local/state/LayerPeek/logs` |
| Cache | `~/.cache/LayerPeek` |
| Aufnahmen | `Videos/LayerPeek` |

Der Temperaturverlauf wird nur im Arbeitsspeicher gehalten. LayerPeek verbindet sich nur mit den Druckern und Kameras,
die Sie hinzufügen, und – sofern Sie die Update-Suche nicht ausschalten – mit GitHub (die Liste der Releases, ohne
Konto, und der Download eines Updates, das Sie starten). Es gibt keine Telemetrie.

## 14. Zugriff auf PrusaLink absichern

PrusaLink auf dem Drucker spricht nur unverschlüsseltes **HTTP**, der Drucker selbst bietet kein HTTPS. Prusa sieht
PrusaLink für das lokale Netzwerk vor und rät davon ab, es aus dem Internet über eine Portweiterleitung am Router zu
erreichen; stattdessen empfiehlt Prusa ein verschlüsseltes VPN. In einem Heimnetz, das nur Sie nutzen, reicht das meist
aus. Lesen Sie weiter, wenn andere Personen oder Geräte das Netzwerk zwischen Ihrem Computer und dem Drucker teilen
(gemeinsames WLAN, Büro, Werkstatt, Wohnheim) oder wenn Sie den Drucker von unterwegs erreichen möchten.

Eine `http://`-Druckeradresse oder eine Kameraadresse, die außerhalb des lokalen Netzwerks liegen kann, bekommt in den
Einstellungen eine Warnung (siehe [3.2 Drucker hinzufügen](#32-drucker-hinzufügen)); speichern lässt sie sich trotzdem.

### 14.1 Worin das Risiko besteht

- **Wer den Datenverkehr** zwischen Computer und Drucker sehen kann, kann ihn mitlesen: den Zustand des Druckers,
  Dateinamen und G-Code, der über die PrusaLink-Weboberfläche hochgeladen wird.
- **Die Anmeldung:** LayerPeek meldet sich mit HTTP Digest an, der einzigen Anmeldung, die der Drucker außer dem
  API-Schlüssel anbietet. Das Passwort selbst wird nicht gesendet, aber Digest auf dem Drucker ist die alte MD5-Variante
  (RFC 2069). Aus einer mitgeschnittenen Anmeldung kann ein Angreifer offline versuchen, das Passwort zu erraten, und
  bis zu 5 Minuten lang dieselbe mitgeschnittene Anfrage wiederholen. Digest schützt den Inhalt nicht: Wer den
  Datenverkehr verändern kann, kann auch die Daten verändern.
- **Der API-Schlüssel:** Werkzeuge, die sich mit dem API-Schlüssel anmelden (Header `X-Api-Key`), senden das
  PrusaLink-Passwort selbst, lesbar für jeden, der mithört. Wählen Sie in PrusaSlicer deshalb **HTTP digest** statt des
  API-Schlüssels.
- **Mit dem Passwort** kann jeder den Drucker über PrusaLink vollständig steuern: Drucke starten und stoppen, Dateien
  hochladen und löschen.

### 14.2 Das Passwort

Der Drucker erzeugt das Passwort selbst; die aktuelle Firmware bildet es aus 15 zufälligen Zeichen aus 57 Buchstaben und
Ziffern (ohne die leicht verwechselbaren 0, O, 1, l und I). Ein solches Passwort aus einer mitgeschnittenen Anmeldung zu
erraten, ist praktisch nicht möglich. Auf Druckern mit Buddy-Firmware können Sie kein eigenes Passwort eingeben, Sie
können nur ein neues erzeugen lassen.

Erzeugen Sie ein neues Passwort, sobald das alte bekannt geworden sein könnte (ein geteiltes Foto des Displays oder des
PrusaLink-QR-Codes, der das Passwort enthält, oder der API-Schlüssel in einem nicht vertrauenswürdigen Netzwerk):

1. Öffnen Sie am Drucker **Einstellungen → Netzwerk → PrusaLink** (*Settings → Network → PrusaLink*) und wählen Sie
   **Kennwort generieren** (*Generate Password*).
2. Öffnen Sie in LayerPeek **Einstellungen → Drucker**, wählen Sie den Drucker, geben Sie auf dem Unterreiter
   **Drucker** das neue Passwort unter **Passwort** ein, klicken Sie auf **Verbindung testen** und **Speichern**.
3. Ändern Sie es auch in anderen Werkzeugen, die PrusaLink nutzen (PrusaSlicer und andere).

### 14.3 Ein getrenntes Netzwerk und die Firewall

- Legen Sie Drucker und Kameras in ein **getrenntes Netzwerk** Ihres Routers (für IoT-Geräte, ein VLAN). Erlauben Sie
  dem Computer mit LayerPeek den Zugriff: TCP-Port **80** des Druckers (PrusaLink) und den RTSP-Port der Kamera
  (standardmäßig **554**). Gastnetzwerke sperren oft Verbindungen zwischen Geräten; sehen Sie im Handbuch Ihres Routers
  nach.
- **Leiten Sie niemals einen Router-Port** an den Drucker weiter. Von unterwegs verbinden Sie sich über ein VPN mit
  Ihrem Heimnetz.
- LayerPeek selbst bietet im Netzwerk nichts an: **PrusaLink öffnen** lauscht nur auf `127.0.0.1` Ihres Computers. Die
  Firewall Ihres Computers braucht für LayerPeek keine neue Regel.

### 14.4 HTTPS über einen Reverse Proxy

Auf einem kleinen Computer neben dem Drucker (zum Beispiel einem Raspberry Pi) läuft ein Reverse Proxy, **Caddy** oder
**nginx**. LayerPeek spricht mit dem Proxy über HTTPS; nur der Proxy spricht mit dem Drucker über unverschlüsseltes
HTTP. Verbinden Sie Proxy und Drucker mit einem kurzen Kabel oder über denselben Switch, und wenn Ihr Router es erlaubt,
lassen Sie nur den Proxy auf den Drucker zugreifen.

- Geben Sie in LayerPeek die Adresse des Proxys als Druckeradresse ein, z. B. `https://printer.home.arpa`. Der Name muss
  zum Proxy führen (ein DNS-Eintrag im Router oder die Datei `hosts`).
- Verwenden Sie **einen Hostnamen oder Port pro Drucker**, keinen Pfad wie `https://proxy/mk4/`. Der Drucker prüft die
  Anmeldung anhand des Pfads der Anfrage; entfernt der Proxy ein solches Präfix, lehnt der Drucker das Passwort ab.
- Die Kamera (RTSP) läuft nicht über den Proxy; LayerPeek verbindet sich direkt mit ihr.

**Caddy** (die Datei `Caddyfile`, `192.168.1.20` ist der Drucker):

```caddyfile
printer.home.arpa {
	tls internal
	reverse_proxy 192.168.1.20
}
```

Mit `tls internal` stellt Caddy das Zertifikat aus seiner eigenen Zertifizierungsstelle (CA) aus. Vertrauen Sie deren
Stammzertifikat auf Ihrem Computer (siehe [14.5](#145-dem-zertifikat-auf-dem-computer-vertrauen)); läuft Caddy als
Linux-Dienst, ist es die Datei `/var/lib/caddy/.local/share/caddy/pki/authorities/local/root.crt`. Caddy gibt den Pfad
und die Anmelde-Header unverändert weiter.

**nginx** (ein `server`-Block, z. B. in `/etc/nginx/conf.d/printer.conf`):

```nginx
server {
    listen 443 ssl;
    server_name printer.home.arpa;
    ssl_certificate     /etc/nginx/tls/printer.crt;
    ssl_certificate_key /etc/nginx/tls/printer.key;
    client_max_body_size 0;

    location / {
        proxy_pass http://192.168.1.20;
    }
}
```

`proxy_pass` ohne Pfad gibt den Pfad unverändert weiter. `client_max_body_size 0` hebt die Grenze von 1 MB auf, damit
das Hochladen von G-Code über die PrusaLink-Weboberfläche funktioniert. nginx braucht ein Zertifikat Ihrer eigenen CA,
zum Beispiel mit OpenSSL erstellt:

```sh
openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -subj "/CN=Printer proxy CA" \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -keyout ca.key -out ca.crt
openssl req -newkey rsa:3072 -nodes -subj "/CN=printer.home.arpa" -keyout printer.key -out printer.csr
printf "subjectAltName=DNS:printer.home.arpa\nextendedKeyUsage=serverAuth\n" > printer.ext
openssl x509 -req -in printer.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 825 \
  -extfile printer.ext -out printer.crt
```

Kopieren Sie `printer.crt` und `printer.key` auf den Proxy und `ca.crt` auf Ihre Computer; bewahren Sie `ca.key` sicher
und außerhalb des Netzwerks auf. Das Serverzertifikat gilt 825 Tage, so lange, wie macOS höchstens akzeptiert.

### 14.5 Dem Zertifikat auf dem Computer vertrauen

LayerPeek akzeptiert nur Zertifikate, denen Ihr System vertraut. Ein selbstsigniertes Zertifikat oder eines von einer
CA, die das System nicht kennt, schlägt fehl: **Verbindung testen** meldet *„Die sichere Verbindung (https) ist
fehlgeschlagen. Versuchen Sie die Adresse mit http:// oder prüfen Sie das Zertifikat des Druckers.“*, der Drucker ist
**Offline** und die **Diagnose** zeigt *„Die sichere (https-)Verbindung zum Drucker ist fehlgeschlagen.“* LayerPeek kann
einem einzelnen Zertifikat nicht selbst vertrauen; fügen Sie das Zertifikat Ihrer CA (`ca.crt` oder Caddys `root.crt`)
dem System hinzu:

- **Windows:** Drücken Sie **Win+R**, starten Sie `certmgr.msc`, klicken Sie mit der rechten Maustaste auf
  **Vertrauenswürdige Stammzertifizierungsstellen → Zertifikate** (*Trusted Root Certification Authorities →
  Certificates*), wählen Sie **Alle Aufgaben → Importieren…** und importieren Sie die Datei in **Vertrauenswürdige
  Stammzertifizierungsstellen**; bestätigen Sie die Sicherheitswarnung. Oder im Terminal: `certutil -user -addstore Root
  ca.crt`.
- **macOS:** Öffnen Sie die **Schlüsselbundverwaltung** (über Spotlight), wählen Sie den Schlüsselbund **Anmeldung**
  (*login*) und ziehen Sie die Datei ins Fenster. Doppelklicken Sie auf das Zertifikat, öffnen Sie **Vertrauen** und
  stellen Sie **Bei Verwendung dieses Zertifikats** auf **Immer vertrauen** (*Always Trust*); bestätigen Sie mit Ihrem
  Passwort.
- **Linux:** Ubuntu, Debian: `sudo cp ca.crt /usr/local/share/ca-certificates/printer-proxy-ca.crt` und dann
  `sudo update-ca-certificates`; Arch, CachyOS: `sudo trust anchor --store ca.crt`. Beenden Sie LayerPeek danach und
  starten Sie es neu.

Führen Sie dann **Verbindung testen** erneut aus.

Quellen: PrusaLink [im lokalen Netzwerk](https://help.prusa3d.com/article/prusa-connect-and-prusalink-explained_302608),
[Portweiterleitung und VPN](https://help.prusa3d.com/article/prusalink-sl1-sl1s_146094), [HTTP digest in
PrusaSlicer](https://help.prusa3d.com/article/prusalink-troubleshooting_304411); Firmware: [Port 80 ohne
TLS](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/lib/WUI/http_lifetime.cpp),
[Digest und
API-Schlüssel](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/lib/WUI/nhttp/req_parser.cpp),
[Gültigkeit der
Nonce](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/src/common/http/types.h),
[Erzeugung des
Passworts](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/lib/WUI/wui.cpp)
und
[Länge](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/src/persistent_stores/store_instances/config_store/constants.hpp),
[PrusaLink-Menü](https://github.com/prusa3d/Prusa-Firmware-Buddy/blob/7d8bf6858b363c453c0617bceab5e66997d8fc25/src/gui/screen_prusa_link.cpp);
[RFC 2069](https://www.rfc-editor.org/rfc/rfc2069); [Caddy
`reverse_proxy`](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy),
[`tls`](https://caddyserver.com/docs/caddyfile/directives/tls),
[Datenverzeichnis](https://caddyserver.com/docs/running); [nginx
`proxy_pass`](https://nginx.org/en/docs/http/ngx_http_proxy_module.html#proxy_pass),
[`client_max_body_size`](https://nginx.org/en/docs/http/ngx_http_core_module.html#client_max_body_size); [Apples
Anforderungen an Zertifikate](https://support.apple.com/en-us/103769),
[Schlüsselbundverwaltung](https://support.apple.com/guide/keychain-access/change-the-trust-settings-of-a-certificate-kyca11871/mac);
[certutil](https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/certutil).

## 15. Fehlerbehebung

**Das Symbol ist nicht zu sehen (Windows).** Klicken Sie im Infobereich auf den Pfeil **`^`** und ziehen Sie das Symbol
von LayerPeek auf die Taskleiste.

**Kein Symbol unter Linux.** GNOME braucht die Erweiterung AppIndicator, und KDE versteckt das Symbol vielleicht hinter
dem Pfeil: siehe [2.3](#23-linux).

**LayerPeek startet unter Linux nicht.** Meldet das AppImage, dass FUSE fehlt, siehe [2.3](#23-linux). Startet es nur
mit `--x11`, schalten Sie in der Registerkarte **Allgemein** **X11 (XWayland) statt Wayland verwenden** ein. Die Protokolle liegen
in `~/.local/state/LayerPeek/logs`.

**Das Passwort ist nach einem Neustart weg (Linux).** Es läuft kein Schlüsselbund. Installieren und starten Sie GNOME
Keyring, KWallet oder KeePassXC (mit eingeschalteter Secret-Service-Integration) und geben Sie das Passwort erneut
ein.

**Der Drucker ist offline.** Prüfen Sie, ob der Drucker eingeschaltet und mit dem Netzwerk verbunden ist, ob die Adresse
stimmt (probieren Sie sie im Browser aus) und ob Ihr Computer im selben Netzwerk ist. Führen Sie in den Einstellungen des
Druckers **Verbindung testen** aus.

**Ungültige Anmeldedaten.** Geben Sie den Benutzernamen und das Passwort aus **Einstellungen → Netzwerk → PrusaLink** am
Drucker erneut ein und speichern Sie.

**Die sichere Verbindung (https) ist fehlgeschlagen.** Die Druckeradresse beginnt mit `https://`. Entweder zeigt sie
direkt auf den Drucker, der kein HTTPS bietet (verwenden Sie `http://`), oder Ihr System vertraut dem Zertifikat des
Proxys nicht: siehe [14.5](#145-dem-zertifikat-auf-dem-computer-vertrauen).

**Keine Verbindung unter macOS.** Möglicherweise ist der Zugriff auf das lokale Netzwerk ausgeschaltet. LayerPeek bietet
dann **Systemeinstellungen öffnen** an; schalten Sie LayerPeek in **Systemeinstellungen → Datenschutz & Sicherheit →
Lokales Netzwerk** ein.

**Die Kamera zeigt „Kein Signal“.** Prüfen Sie die RTSP-Adresse mit **Kamera testen** und ob die Kamera eingeschaltet
und erreichbar ist. Schreiben Sie keinen Benutzernamen und kein Passwort in die Adresse.

**Das Kamerabild ist beschädigt oder schwarz** (Adresse und **Kamera testen** sind in Ordnung). Stellen Sie
**Einstellungen → Kamera → Hardware-Dekodierung** auf **Aus** und speichern Sie; das Kamerafenster dekodiert dann mit
dem Prozessor (siehe [11.6](#116-kamera)).

**Benachrichtigungen erscheinen nicht.** Verwenden Sie **Testbenachrichtigung senden** in **Einstellungen → Allgemein**
und prüfen Sie **Nicht stören** (Windows) bzw. **Fokus** (macOS).

**Einen Fehler melden.** Öffnen Sie **Über** im Menü des Symbols:

- **Diagnosepaket speichern…** speichert eine ZIP-Datei mit den Protokollen, Versions- und Systeminformationen und den
  Einstellungen, **ohne Passwörter und Schlüssel**. Hängen Sie sie an Ihre Fehlermeldung an.
- **Infos in die Zwischenablage kopieren** kopiert einen kurzen Bericht.
- **Protokollordner öffnen** öffnet die Protokolle.

Wenn Sie um ein ausführliches Protokoll gebeten werden, schalten Sie in **Einstellungen → Allgemein** die
**Ausführliche Protokollierung (Debug)** ein, wiederholen Sie das Problem, speichern Sie das Paket und schalten Sie die
ausführliche Protokollierung wieder aus.

Melden Sie Fehler und Ideen in den [Issues](https://github.com/pfoltynek/LayerPeek/issues) auf GitHub. Bitte geben Sie
Ihr Druckermodell, die Firmwareversion und Ihr Betriebssystem an.

## 16. Deinstallation

- **Windows, installierte Version:** **Einstellungen → Apps → Installierte Apps → LayerPeek → Deinstallieren**.
- **Windows, ZIP-Version:** Beenden Sie LayerPeek und löschen Sie seinen Ordner.
- **macOS:** Beenden Sie LayerPeek (**Beenden** in seinem Menü) und bewegen Sie **LayerPeek** aus dem Ordner
  **Programme** in den Papierkorb.
- **Linux:** **Deinstallieren…** in der Registerkarte **Autostart und Updates** entfernt LayerPeek aus dem Anwendungsmenü und aus
  dem Start nach der Anmeldung und beendet es; löschen Sie danach die AppImage-Datei (**Ordner öffnen** zeigt sie).
  Löschen Sie nur die Datei, bleibt der Menüeintrag zurück.

Bei der Deinstallation bleiben Ihre Einstellungen, Passwörter und Aufnahmen erhalten. Um auch sie zu entfernen, löschen
Sie die Ordner aus [13](#13-wo-ihre-daten-gespeichert-werden) und die Einträge von LayerPeek in der
Anmeldeinformationsverwaltung (Windows) bzw. in der Schlüsselbundverwaltung (macOS).

Unter Linux löschen Sie die Ordner aus [13](#13-wo-ihre-daten-gespeichert-werden) und die Einträge `LayerPeek/…` im
Schlüsselbund (GNOME: die App **Passwörter und Verschlüsselung**, KDE: **KWalletManager**).
