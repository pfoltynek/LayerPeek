---
id: T-265
title: Linux – AppImage přes Velopack (instalace, aktualizace, vydání `linux-x64` v GitHub Releases)
status: todo
owner: qa-reviewer + ui-dev
priority: P2
platform: linux
depends_on: [T-264]
---

> **Rozhodnutí uživatele 2026-11-28 (T-265 otázka 1):** jediný formát pro Linux je **AppImage přes Velopack** – žádný
> `.tar.gz`, AUR, `.deb`/`.rpm` ani Flatpak. Využije stávající mechanismus aktualizací Velopacku (`VelopackUpdateEngine`,
> podepsaný feed T-181); Linux potřebuje `ReleaseOs.Linux` + `SHA256SUMS-linux.txt` (`src/LayerPeek.App/Updates/ReleaseOs.cs`)
> a rozpoznání AppImage ve `VelopackInstallation` (proměnná prostředí `APPIMAGE`).

> **Rozhodnutí uživatele 2026-11-28 (T-265 otázka 2):** první vydání pro Linux vyjde až po dokončení celého rozpadu
> T-253 až T-271 (ne MVP s kamerou napřed, ne předběžné vydání).

> **Rozhodnutí uživatele 2026-11-28 (T-265 otázka 3):** stačí podepsaný feed (T-181) a `SHA256SUMS`; žádný podpis GPG ani
> Sigstore.

> **Rozhodnutí uživatele 2026-11-28 (T-265 otázka 1 architekta, nabídka aplikací):** přidání AppImage do nabídky
> aplikací se nabídne **při prvním spuštění spolu s autostartem** (T-266) a jde vrátit v Nastavení.

> **Rozhodnutí uživatele 2026-11-28 (T-265 otázka 2 architekta, odinstalace):** tlačítko **„Odinstalovat“** v Nastavení
> odebere položku v nabídce aplikací a autostart; soubor AppImage smaže uživatel sám – dialog ukáže, kde leží.

## Cíl
Uživatel Linuxu si z GitHub Releases stáhne `.AppImage`, uloží ho do složky s právem zápisu, spustí a dostává aktualizace
stejně jako na Windows/macOS (T-017, T-019, T-055, T-058, T-181). Dnes `ReleaseOs` vrací pro Linux `null`,
`VelopackInstallation` zná jen Windows a macOS a `scripts/release-*.ps1` neznají Linux.

Velopack na Linuxu (https://docs.velopack.io/packaging/operating-systems/linux): vytvoří jen `.AppImage` (bez
instalátoru); aktualizace se stáhne do `/var/tmp` a nahradí `.AppImage`, v chráněné složce přes `pkexec`; integraci do
nabídky aplikací Velopack nedělá.

## Rozsah
- Skript v `scripts/` (vzor `release-build.ps1`, běh v buildovacím kontejneru T-253/T-264): `vpk pack` pro `linux-x64`
  → `.AppImage`, `SHA256SUMS-linux.txt`, podepsaný feed (`releases.linux-x64.json` + `.sig`, T-181), `build-info.json`,
  zdrojový archiv FFmpeg (`ffmpeg-source-<verze>-linux.tar.xz`, T-199) pro LGPL. Verze `vpk` shodná s Windows/macOS
  (`docs/velopack.md`).
- Obsah AppDir: soubor `.desktop` (název, ikona, `Categories`, `StartupWMClass` = app-id z T-256/T-260,
  `X-GNOME-UsesNotifications`), ikony (PNG 16–512 + SVG; ui-designer ověří vykreslení).
- **Ikona oken na Waylandu** (zjištěno 2026-11-29 v T-264: okna i položka na hlavním panelu mají jen výchozí ikonu
  Waylandu; Avalonia 12.1.6 `Window.Icon` na Waylandu ignoruje, KWin i GNOME Shell berou ikonu z `.desktop` podle app-id
  okna): kromě `LayerPeek.desktop` nainstalovat i skrytý `LayerPeek.MiniPreview.desktop` (`NoDisplay=true`, stejné
  `Icon=`) pro malý náhled s vlastním app-id z T-260; ověřit ikonu v záhlaví a na panelu u všech oken (KDE i GNOME,
  Wayland i X11).
- **Integrace do prostředí** (Velopack ji nedělá): při prvním spuštění z AppImage nabídnout přidání do nabídky aplikací
  (`~/.local/share/applications/<id>.desktop` a ikony v `~/.local/share/icons/hicolor`), aktualizace `Exec` po přesunu
  AppImage; spolu s nabídkou autostartu z T-266 (jeden dialog / krok prvního spuštění – návrh ui-designer). Lokalizované
  texty ve všech `Strings.*.resx`.
- **Umístění AppImage:** aktualizace vyžadují složku s právem zápisu uživatele (např. `~/Applications`); příručka (T-269)
  to doporučí. Spuštění z místa bez práva zápisu (např. připojený disk jen pro čtení, `/opt` root) – aplikace to rozpozná
  a v Nastavení / kontrole aktualizací ukáže vysvětlení místo nefunkční aktualizace (nebo `pkexec`, jak to dělá Velopack –
  chování zapsat).
- **FUSE:** zjistit, zda AppImage od Velopacku potřebuje `libfuse2` (Ubuntu ji ve výchozí instalaci nemá; 24.04 ji nabízí jako
  `libfuse2t64`) nebo používá statický runtime typu 2 s `fusermount3`; výsledek na každé distribuci matice z T-270 a postup
  pro uživatele (instalace balíčku nebo `--appimage-extract-and-run`) do příručky.
- Aktualizace: `ReleaseOs.Linux` (kontrola nových verzí na GitHubu filtruje podle `SHA256SUMS-<os>.txt`, T-113);
  `VelopackInstallation.IsInstalledLinux` podle `APPIMAGE` (+ ověření, že soubor existuje); hooky instalace/odinstalace
  (`VelopackStartup`); mimo AppImage (např. `dotnet run`) jen notifikace o nové verzi jako dnes mimo instalaci.
- Nahrání do stejného GitHub vydání jako Windows/macOS (`release-upload.ps1`, `release-publish.ps1`); vydání sestavené jen
  na Windows/Macu zůstává platné.
- **Odinstalace:** tlačítko „Odinstalovat“ v Nastavení (jen na Linuxu v AppImage) odebere `.desktop`, ikony a autostart
  (T-266) a v dialogu ukáže cestu k souboru AppImage (z `APPIMAGE`), který uživatel smaže sám; aplikace pak skončí.
  Nastavení, data a klíčenka zůstávají (zapsat do příručky, jak je smazat). Vrácení integrace do nabídky bez odinstalace
  (volba v Nastavení) podle rozhodnutí výše. Návrh umístění a textů: ui-designer; texty ve všech `Strings.*.resx`.
- Testy: Pester pro skripty, unit testy `ReleaseOs`/`VelopackInstallation`/integrace do nabídky pro Linux; E2E aktualizace
  (obdoba `MacUpdateE2ETests`) proti testovacímu feedu, pokud jde v kontejneru/na hostiteli bez FUSE omezení – jinak
  ruční bod v T-270.

## Akceptační kritéria
- [ ] Skript vydání na Linuxu v buildovacím kontejneru vytvoří `.AppImage`, `SHA256SUMS-linux.txt` a podepsaný feed;
      Pester testy projdou
- [ ] AppImage se spustí na všech distribucích matice z T-270; požadavek FUSE / `libfuse2` zjištěný pro každou a popsaný
      (souhrn v poznámkách, jednotlivé ruční běhy jako body T-270)
- [ ] První spuštění z AppImage nabídne přidání do nabídky aplikací spolu s autostartem (jednou); po přijetí je
      LayerPeek v nabídce s ikonou a spustí se; v Nastavení jde přidání vrátit
- [ ] Aktualizace z verze N na N+1 přes testovací feed funguje pro AppImage ve složce s právem zápisu (např.
      `~/Applications`); umístění bez práva zápisu je rozpoznané a vysvětlené
- [ ] Kontrola aktualizací na Linuxu hlásí jen vydání, která obsahují `SHA256SUMS-linux.txt`
- [ ] Tlačítko „Odinstalovat“ v Nastavení odebere položku nabídky, ikony a autostart a ukáže cestu k AppImage (testy +
      UI test); po smazání souboru uživatelem nezůstane v nabídce ani autostartu nic
- [ ] Licence nových nástrojů (Velopack pro Linux, AppImage runtime) ověřené a zapsané v poznámkách
- [ ] `docs/architecture.md` (řádky „Autostart, balení“ a „Vydání“) a `docs/velopack.md` doplněné o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

> **Poznámka z T-256 (2026-11-29):** app-id oken na Waylandu (`xdg_toplevel.set_app_id`) je název vstupního sestavení
> `LayerPeek` (`WaylandPlatformOptions.AppId` se nenastavuje), třída okna na X11 stejná; soubor `.desktop` se má jmenovat
> `LayerPeek.desktop` (případně `StartupWMClass=LayerPeek`), aby okna dostala ikonu aplikace a panel je přiřadil.

> **Poznámka z T-259 (2026-11-29):** notifikace posílají hint `desktop-entry` = `LayerPeek` a prázdnou `app_icon`; server
> si ikonu bere z `LayerPeek.desktop` (pole `Icon=`), takže instalace musí ikonu nainstalovat do tématu ikon (hicolor)
> pod jménem z desktopového souboru – do té doby jsou notifikace bez ikony aplikace.

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
