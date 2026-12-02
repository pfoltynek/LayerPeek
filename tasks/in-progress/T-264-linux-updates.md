---
id: T-264
title: Linux – kontrola a instalace aktualizací (`ReleaseOs.Linux`, `SHA256SUMS-linux.txt`, Velopack AppImage, kanály balíčků)
status: in-progress
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254 – AppImage přes Velopack s automatickými aktualizacemi jako na Windows /
> macOS; `.deb`, `.rpm`, AUR a Flathub jsou další kanály. Navazuje na T-058 (kontrola aktualizací), T-113 (oddělené
> vydání OS pod jednou verzí), T-181 (podepsaný feed).

## Cíl
Aplikace na Linuxu rozpozná, jak byla nainstalovaná: v AppImage od Velopacku stáhne a nainstaluje aktualizaci
z podepsaného feedu `releases.linux-x64.json` / `releases.linux-arm64.json` (T-181); u deb / rpm / AUR / `.tar.gz` jen
upozorní na novou verzi s odkazem na stránku vydání (jako ZIP na Windows) a ve Flatpaku kontrolu aktualizací vypne
(rozhodnuto 2026-11-29). Vydání se počítá pro Linux, až když má `SHA256SUMS-linux.txt`.

## Rozsah
- **`Updates/ReleaseOs.cs`:** hodnota `Linux`, `Current` pro `OperatingSystem.IsLinux()`, `ChecksumFileName` =
  `SHA256SUMS-linux.txt` – **jeden soubor pro `linux-x64` i `linux-arm64`** (jako Windows x64 + ARM64), nahrává se
  poslední a vydání se pro Linux počítá, až když v něm je (rozhodnuto 2026-11-29; shodně se `Get-ChecksumFileName`
  v `scripts/ReleaseTools`, úpravu skriptů dělá T-266);
  testy `GitHubReleaseChecker` s vydáním bez / s linuxovým souborem.
- **Kanál distribuce:** nová čistá funkce (testovatelná) z prostředí procesu: AppImage od Velopacku (proměnná `APPIMAGE`
  + značky Velopacku – ověřit, co Velopack na Linuxu vytváří; `VelopackInstallation.IsInstalledOnThisOs` dnes jen
  Windows / macOS), Flatpak (`FLATPAK_ID`), balíček deb/rpm/AUR (cesta `/usr/lib/layerpeek/` nebo značkový soubor
  z balíčku, T-267), jinak „rozbalený archiv / vývoj“. Zapsat do logu a do Diagnostiky (informace pro podporu).
- **Velopack AppImage:** `Installer/VelopackStartup.cs` a `VelopackInstallation.cs` pro Linux; `VelopackApp.Run()` jako
  první v `Main`; `AppUpdates` / `VelopackUpdateEngine` přes `SignedUpdateSource` (feed RID `linux-x64` / `linux-arm64`).
  Podle dokumentace Velopacku (https://docs.velopack.io/packaging/operating-systems/linux) se aktualizace stáhne do
  `/var/tmp` a soubor `.AppImage` se nahradí; v privilegované složce se Velopack zeptá na sudo přes `pkexec`. Restart po
  aktualizaci a proměnné prostředí (testovací režim jako na macOS) ověřit.
- **Ostatní kanály** (rozhodnuto 2026-11-29):
  - **deb / rpm / AUR / `.tar.gz`:** kontrola aktualizací jen **upozorní** na novou verzi s odkazem na stránku vydání
    (`GitHubReleaseChecker`, stejně jako ZIP na Windows), nic nestahuje ani neinstaluje; u balíčků text může doplnit
    pokyn „aktualizujte přes správce balíčků“ (návrh textu ui-dev, schválení uživatelem, všech 8 jazyků);
  - **Flatpak / Flathub:** kontrola aktualizací **vypnutá** (aktualizuje Flatpak / obchod; pravidla Flathubu
    https://docs.flathub.org/docs/for-app-authors/requirements); volby aktualizací v Nastavení se ve Flatpaku
    ukážou zakázané s vysvětlením „aktualizace zajišťuje Flatpak“ (pravidlo T-260 pro nefunkční volby, potvrzeno
    uživatelem 2026-11-29; nový text ve všech 8 jazycích).
- **Testy:** `ReleaseOs`, rozpoznání kanálu (tabulka prostředí), výběr zdroje aktualizací; E2E aktualizace AppImage
  z lokálního testovacího feedu (obdoba `MacUpdateE2ETests`) – jen na Linuxu s `vpk`, jinak skip.
- **Dokumentace:** `docs/architecture.md` (Kontrola aktualizací – Linux), `docs/velopack.md` (Linux).

## Akceptační kritéria
- [x] `ReleaseOs.Linux` a `SHA256SUMS-linux.txt`; vydání bez linuxového souboru se na Linuxu nenabídne (test)
- [ ] Rozpoznání kanálu (AppImage Velopack, Flatpak, balíček, archiv) s testy, zobrazené v Diagnostice a v logu (fork: fork má jen AppImage, viz T-254 otázka 6)
- [x] AppImage: aktualizace z podepsaného lokálního testovacího feedu se stáhne, ověří podpis, nahradí `.AppImage`
      a aplikace se znovu spustí (E2E na Linuxu nebo ručně → T-270) (fork: fork: `LinuxUpdateE2ETests`, aktualizace z N na N+1)
- [ ] deb / rpm / AUR / `.tar.gz` jen upozorní s odkazem na stránku vydání; Flatpak kontrolu vypne (testy) (fork: chybí (T-254 otázka 6))
- [ ] Jeden `SHA256SUMS-linux.txt` pro obě architektury; bez něj se vydání na Linuxu nenabídne (test) (fork: fork jen `linux-x64`)
- [x] `docs/architecture.md` a `docs/velopack.md` aktuální
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Aktualizace mimo AppImage~~ → deb / rpm / AUR: jen upozornit s odkazem na stránku vydání (jako ZIP na Windows);
   Flathub: kontrola vypnutá (rozhodnuto 2026-11-29). `.tar.gz` se chová jako deb / rpm (T-266 otázka 2).
2. ~~Kontrolní součty pro obě architektury~~ → jeden `SHA256SUMS-linux.txt` pro x64 i arm64, nahraný poslední (jako
   Windows); vydání se pro Linux počítá, až když je nahraný (rozhodnuto 2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Aktualizace AppImage přes Velopack jsou hotové ve forku (původní úkol T-265, společně s T-266). Původní úkoly forku: T-265 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-265 (done)

> Linux – AppImage přes Velopack (instalace, aktualizace, vydání `linux-x64` v GitHub Releases). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-266 otázka 1):** jediný formát pro Linux je **AppImage přes Velopack** – žádný
> `.tar.gz`, AUR, `.deb`/`.rpm` ani Flatpak. Využije stávající mechanismus aktualizací Velopacku (`VelopackUpdateEngine`,
> podepsaný feed T-181); Linux potřebuje `ReleaseOs.Linux` + `SHA256SUMS-linux.txt` (`src/LayerPeek.App/Updates/ReleaseOs.cs`)
> a rozpoznání AppImage ve `VelopackInstallation` (proměnná prostředí `APPIMAGE`).

> **Rozhodnutí uživatele 2026-11-28 (T-266 otázka 2):** první vydání pro Linux vyjde až po dokončení celého rozpadu
> T-254 až T-270 a T-274 až T-284 (ne MVP s kamerou napřed, ne předběžné vydání).

> **Rozhodnutí uživatele 2026-11-28 (T-266 otázka 3):** stačí podepsaný feed (T-181) a `SHA256SUMS`; žádný podpis GPG ani
> Sigstore.

> **Rozhodnutí uživatele 2026-11-28 (T-266 otázka 1 architekta, nabídka aplikací):** přidání AppImage do nabídky
> aplikací se nabídne **při prvním spuštění spolu s autostartem** (T-259) a jde vrátit v Nastavení.

> **Rozhodnutí uživatele 2026-11-28 (T-266 otázka 2 architekta, odinstalace):** tlačítko **„Odinstalovat“** v Nastavení
> odebere položku v nabídce aplikací a autostart; soubor AppImage smaže uživatel sám – dialog ukáže, kde leží.

### Cíl
Uživatel Linuxu si z GitHub Releases stáhne `.AppImage`, uloží ho do složky s právem zápisu, spustí a dostává aktualizace
stejně jako na Windows/macOS (T-017, T-019, T-055, T-058, T-181). Dnes `ReleaseOs` vrací pro Linux `null`,
`VelopackInstallation` zná jen Windows a macOS a `scripts/release-*.ps1` neznají Linux.

Velopack na Linuxu (https://docs.velopack.io/packaging/operating-systems/linux): vytvoří jen `.AppImage` (bez
instalátoru); aktualizace se stáhne do `/var/tmp` a nahradí `.AppImage`, v chráněné složce přes `pkexec`; integraci do
nabídky aplikací Velopack nedělá.

### Rozsah
- Skript v `scripts/` (vzor `release-build.ps1`, běh v buildovacím kontejneru T-255/T-255): `vpk pack` pro `linux-x64`
  → `.AppImage`, `SHA256SUMS-linux.txt`, podepsaný feed (`releases.linux-x64.json` + `.sig`, T-181), `build-info.json`,
  zdrojový archiv FFmpeg (`ffmpeg-source-<verze>-linux.tar.xz`, T-199) pro LGPL. Verze `vpk` shodná s Windows/macOS
  (`docs/velopack.md`).
- Obsah AppDir: soubor `.desktop` (název, ikona, `Categories`, `StartupWMClass` = app-id z T-260/T-260,
  `X-GNOME-UsesNotifications`), ikony (PNG 16–512 + SVG; ui-designer ověří vykreslení).
- **Ikona oken na Waylandu** (zjištěno 2026-11-29 v T-255: okna i položka na hlavním panelu mají jen výchozí ikonu
  Waylandu; Avalonia 12.1.6 `Window.Icon` na Waylandu ignoruje, KWin i GNOME Shell berou ikonu z `.desktop` podle app-id
  okna): kromě `LayerPeek.desktop` nainstalovat i skrytý `LayerPeek.MiniPreview.desktop` (`NoDisplay=true`, stejné
  `Icon=`) pro malý náhled s vlastním app-id z T-260; ověřit ikonu v záhlaví a na panelu u všech oken (KDE i GNOME,
  Wayland i X11).
- **Integrace do prostředí** (Velopack ji nedělá): při prvním spuštění z AppImage nabídnout přidání do nabídky aplikací
  (`~/.local/share/applications/<id>.desktop` a ikony v `~/.local/share/icons/hicolor`), aktualizace `Exec` po přesunu
  AppImage; spolu s nabídkou autostartu z T-259 (jeden dialog / krok prvního spuštění – návrh ui-designer). Lokalizované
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
  (T-259) a v dialogu ukáže cestu k souboru AppImage (z `APPIMAGE`), který uživatel smaže sám; aplikace pak skončí.
  Nastavení, data a klíčenka zůstávají (zapsat do příručky, jak je smazat). Vrácení integrace do nabídky bez odinstalace
  (volba v Nastavení) podle rozhodnutí výše. Návrh umístění a textů: ui-designer; texty ve všech `Strings.*.resx`.
- Testy: Pester pro skripty, unit testy `ReleaseOs`/`VelopackInstallation`/integrace do nabídky pro Linux; E2E aktualizace
  (obdoba `MacUpdateE2ETests`) proti testovacímu feedu, pokud jde v kontejneru/na hostiteli bez FUSE omezení – jinak
  ruční bod v T-270.

### Akceptační kritéria
- [x] Skript vydání na Linuxu v buildovacím kontejneru vytvoří `.AppImage`, `SHA256SUMS-linux.txt` a podepsaný feed;
      Pester testy projdou (feed podepisuje stejná cesta jako na Windows/macOS; produkční klíč tu není, běh s
      `-SkipFeedSignature`; podpis testovacím klíčem ověřil E2E test)
- [x] AppImage se spustí na všech distribucích matice z T-270; požadavek FUSE / `libfuse2` zjištěný pro každou a popsaný
      (souhrn v poznámkách, jednotlivé ruční běhy jako body T-270) – M5 ověřen; M1–M4 → přesunuto do T-270
- [x] První spuštění z AppImage nabídne přidání do nabídky aplikací spolu s autostartem (jednou); po přijetí je
      LayerPeek v nabídce s ikonou a spustí se; v Nastavení jde přidání vrátit – autostart do dialogu doplní T-259
      (rozhodnutí uživatele 2026-11-29); testy a UI testy hotové, vizuální kontrola nabídky a ikon oken → přesunuto do T-270
- [x] Aktualizace z verze N na N+1 přes testovací feed funguje pro AppImage ve složce s právem zápisu (např.
      `~/Applications`); umístění bez práva zápisu je rozpoznané a vysvětlené (E2E `LinuxUpdateE2ETests` prošel; ruční
      ověření složky bez práva zápisu → přesunuto do T-270)
- [x] Kontrola aktualizací na Linuxu hlásí jen vydání, která obsahují `SHA256SUMS-linux.txt`
- [x] Tlačítko „Odinstalovat“ v Nastavení odebere položku nabídky, ikony a autostart a ukáže cestu k AppImage (testy +
      UI test); po smazání souboru uživatelem nezůstane v nabídce ani autostartu nic (autostart doplní T-259; ruční běh →
      přesunuto do T-270)
- [x] Licence nových nástrojů (Velopack pro Linux, AppImage runtime) ověřené a zapsané v poznámkách
- [x] `docs/architecture.md` (řádky „Autostart, balení“ a „Vydání“) a `docs/velopack.md` doplněné o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

> **Poznámka z T-260 (2026-11-29):** app-id oken na Waylandu (`xdg_toplevel.set_app_id`) je název vstupního sestavení
> `LayerPeek` (`WaylandPlatformOptions.AppId` se nenastavuje), třída okna na X11 stejná; soubor `.desktop` se má jmenovat
> `LayerPeek.desktop` (případně `StartupWMClass=LayerPeek`), aby okna dostala ikonu aplikace a panel je přiřadil.

> **Poznámka z T-258 (2026-11-29):** notifikace posílají hint `desktop-entry` = `LayerPeek` a prázdnou `app_icon`; server
> si ikonu bere z `LayerPeek.desktop` (pole `Icon=`), takže instalace musí ikonu nainstalovat do tématu ikon (hicolor)
> pod jménem z desktopového souboru – do té doby jsou notifikace bez ikony aplikace.

### Otevřené otázky
- (rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)
- Rozhodnutí uživatele 2026-11-29: integrace do nabídky, dialog prvního spuštění a odinstalace v T-266, autostart do nich
  doplní T-259.
- Rozhodnutí uživatele 2026-11-29 (LGPL libfuse v runtime AppImage): ke každému vydání pro Linux se přikládá
  `appimage-runtime-source-<verze>-linux.tar.xz` se zdroji runtime a libfuse.

### Poznámky k implementaci
Hotovo 2026-11-29 na M5 (CachyOS, KDE Plasma 6 Wayland), balení v kontejneru Ubuntu 24.04 (Podman), `vpk` 1.2.161.

**Skripty vydání**
- `release-build.ps1` na Linuxu: po buildu, testech, publishi, kontrole glibc a smoke testu (T-255) kroky `appimage`,
  `appimage-runtime-source` a `ffmpeg-source`; feed se podepisuje jako na ostatních OS. Výstup ověřeného běhu
  (`-SkipFeedSignature`): `LayerPeek-1.1.0-linux-x64.AppImage` 31,1 MB, `LayerPeek-1.1.0-linux-x64-full.nupkg`,
  `releases/assets.linux-x64.json`, `RELEASES-linux-x64`, `appimage-runtime-source-1.1.0-linux.tar.xz` 4,4 MB,
  `ffmpeg-source-1.1.0-linux.tar.xz` 11,5 MB, `SHA256SUMS-linux.txt`.
- `build/linux/pack-appimage.sh` (v kontejneru): vlastní `LayerPeek.AppDir` (`AppRun`, `LayerPeek.desktop` v kořeni a spolu
  se skrytým `LayerPeek.MiniPreview.desktop` v `usr/share/applications`, ikony `build/linux/appimage/icons/hicolor`
  16–512 px vyrenderované `build/linux/render-icons.sh` – do 32 px zjednodušený návrh jako `.ico` – a SVG, publish bez
  `*.pdb`/`*.dbg`), `vpk pack` doplní `UpdateNix` a `sq.version`. `Get-LinuxAppDirProblems` kontroluje rozbalenou AppImage.
  Kontejner má nově `squashfs-tools`.
- Runtime AppImage: statický type2-runtime `3d17002` se staticky přilinkovanou libfuse 3.15.0 (LGPL-2.1) – podle
  rozhodnutí uživatele se přikládají zdroje (`$script:AppImageRuntime`, kontrola commitu, verze libfuse a verze `vpk`).
- Moduly: `linux-x64` dál `Uploadable = $false` (první vydání po T-254 až T-270 a T-274 až T-284); nahrání, zveřejnění a věta o zdrojích
  FFmpeg v poznámkách vydání jsou připravené pro tři OS (`Get-ExpectedReleaseOs`). `release.ps1`/`release-upload.ps1`
  na Linuxu dál odmítnou běžet (tok vydání na třech strojích přijde s prvním vydáním pro Linux).

**Aplikace**
- `ReleaseOs.Linux` + `SHA256SUMS-linux.txt`; `VelopackInstallation.IsInstalledLinux` (jako `LinuxVelopackLocator`);
  `VelopackStartup` na Linuxu bez hooků; `VelopackUpdateEngine` i pro Linux; ve složce bez práva zápisu (`access(2)`)
  jen nalezení verze a rada v Nastavení (`SettingsUpdateMoveAppImage`; Velopack by jinak žádal `pkexec`).
- `LinuxDesktopIntegration` (`IAppMenuEntry`): položky `.desktop` s `Exec`/`TryExec` a značkou, ikony, odebrání jen
  vlastních položek, sledování přesunu AppImage; `AppMenuOfferWindow` (jednou při prvním startu z AppImage),
  sekce Nabídka aplikací a „Odinstalovat…“ na záložce Spuštění a aktualizace, `UninstallWindow`. Data home přes
  `AppEnvironment.DesktopDataHome` (testovací režim do své složky). 16 nových textů v 8 jazycích.
- Licence: Velopack (MIT) beze změny; nová položka „AppImage runtime“ (MIT AND LGPL-2.1-only AND BSD-2-Clause AND
  BSD-3-Clause AND Zlib) s texty runtime, musl, libfuse, squashfuse, zstd a zlib; nový balíček NuGet žádný.

**FUSE (souhrn):** runtime je statický, `libfuse2` nepotřebuje; potřebuje program `fusermount3` nebo `fusermount`
(balíček `fuse3` / `fuse`), bez něj `--appimage-extract-and-run`. M5: `fuse3` i `fuse2` nainstalované, AppImage se
připojila přes FUSE. M1–M4 → T-270.

**Testy:** `LinuxDesktopIntegrationTests` (Exec/escapování, zápis a odebrání, cizí položka nedotčena, přesun, značka,
instalace AppImage, Velopack jen v AppImage), `GitHubReleaseCheckerTests` (Linux jen s `SHA256SUMS-linux.txt`),
`SettingsAppMenuUiTests`, `AppMenuWindowsUiTests` (8 jazyků, nejmenší obrazovka), `ThirdPartyLicensesTests`, Pester
(výstup Velopacku, argumenty balení, kontrola AppDir, runtime a jeho zdroje, FFmpeg zdroj pro Linux), E2E na vyžádání
`LinuxUpdateE2ETests` (`LAYERPEEK_E2E=1`: AppImage 1.1.0 → 1.1.1 z místního feedu, nepodepsaný feed odmítnut) – prošel.
Navíc oprava testovacího pomocníka `TcpListenerTable` (na Linuxu `/proc/net/tcp` při čtení opakuje řádky; v kontejneru
kvůli tomu selhal test).

**Přesunuto do T-270:** spuštění na M1–M4 a FUSE, nabídka a ikony oken/panelu/notifikací na GNOME i KDE, přesun AppImage,
složka bez práva zápisu, odinstalace, aktualizace ze skutečného GitHub feedu u prvního vydání. **T-269:** poznámka pro
příručku.
