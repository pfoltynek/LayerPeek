---
id: T-255
title: Linux – zelený build a testy, Native AOT publish `linux-x64` bez FFmpeg a cesty dat podle XDG (přípravný úkol, první na Linuxu)
status: in-progress
owner: qa-reviewer
priority: P2
platform: linux
depends_on: []
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Obdoba T-095 (první úkol na Macu): na Linuxu se nejdřív zprovozní build,
> testy a AOT publish, teprve potom platformní služby (T-256 až T-264).

## Cíl
Na čistém Ubuntu 24.04 (nebo Debianu 13) s .NET SDK podle `global.json` projde `dotnet build` a `dotnet test` bez chyb
a varování, `dotnet publish src/LayerPeek.App -c Release -r linux-x64` vytvoří Native AOT binárku a aplikace se na X11
nebo XWayland spustí s ikonou v tray (zatím s náhradními službami: bez hesel, notifikací a autostartu). Kamera zatím
vypnutá (FFmpeg pro Linux je T-256).

## Rozsah
- **Build:** `build/FFmpeg.targets` dnes na Linuxu „nic nedělá“ (komentář „Elsewhere nothing happens“) – ověřit, že
  build i publish bez knihoven FFmpeg projdou a kamera v aplikaci ukáže srozumitelný stav „FFmpeg nedostupný“ (stejně
  jako `-p:LayerPeekFFmpegEnabled=false`).
- **Native AOT `linux-x64`:** prerekvizity podle https://learn.microsoft.com/dotnet/core/deploying/native-aot/
  (Ubuntu: `clang`, případně `zlib1g-dev`; Fedora: `clang`). Kontrola: binárka je ELF x86-64, `ldd` vypíše jen
  systémové knihovny (glibc, libm, libz, ICU, fontconfig, X11 přes SkiaSharp/Avalonia) – seznam zapsat do
  `docs/prerequisites.md` (běhové závislosti pro balíčky T-266 až T-268). Minimální glibc 2.35 zajistí až build vydání
  v prostředí Ubuntu 22.04 (T-266); tady jen zjistit nejvyšší požadovanou verzi symbolů (`objdump -T | grep GLIBC_`).
- **ICU / globalizace:** AOT aplikace na Linuxu potřebuje `libicu`, pokud neběží v režimu invariant globalization
  (lokalizace UI a formáty čísel/dat). Ověřit chování bez ICU (chybová hláška / pád) a zapsat do prerekvizit a závislostí
  balíčků.
- **Testy:** `dotnet test` celého řešení na Linuxu. Očekávané úpravy:
  - E2E skutečné aplikace (`tests/LayerPeek.App.E2E.Tests`, FlaUI) se mimo Windows přeskočí se `SkipReason` (ověřit,
    že se nespouští a nepadají);
  - headless UI testy (`tests/LayerPeek.App.UiTests`, `LayerPeek.App.UiTests.SystemFont`) na Linuxu běží
    **s přibaleným Inter** (rozhodnuto 2026-11-29, písmo Inter na Linuxu podle T-260): testy rozložení (přetékání,
    velikosti, všech 8 jazyků) běží; **porovnání pixelů / snímků proti předlohám (`SnapshotAssert`) se na Linuxu
    přeskočí** se `SkipReason` („snímky jen Windows / macOS“), vlastní sada předloh pro Linux nevzniká;
  - testy webu přes proxy (`tests/LayerPeek.E2E.Tests`) s Microsoft Edge pro Linux (`microsoft-edge-stable`), bez Edge
    se přeskočí;
  - Pester testy skriptů (`pwsh` na Linuxu, `tests/LayerPeek.Scripts.Tests`) – opravit předpoklady cest a OS;
  - testy, které testují „jiný OS“ přes `OperatingSystem.IsWindows()` / `IsMacOS()` (fallbacky), mají na Linuxu
    projít a mít smysl (např. `InstanceTransports`, `ProcessUrlLauncher`, `FileRetry` s errno Linuxu).
- **Spuštění aplikace:** `dotnet run --project src/LayerPeek.App` i AOT binárka na KDE Plasma (Wayland session, tedy
  XWayland) a na GNOME s AppIndicator: ikona v tray, menu, okno Nastavení a Diagnostika se otevřou, přidání tiskárny
  ze simulátoru (`tools/PrusaSimulator`, bez hesla – hesla až T-257). Chyby nad rámec zapsat jako body do T-260 nebo jako
  nové úkoly.
- **Cesty dat podle XDG Base Directory** (rozhodnuto 2026-11-29, https://specifications.freedesktop.org/basedir-spec/latest/):
  dnes `AppDataPaths` na Linuxu: nastavení `SpecialFolder.ApplicationData` = `~/.config/LayerPeek`, logy
  `SpecialFolder.LocalApplicationData` = `~/.local/share/LayerPeek/logs`, cache `~/.local/share/LayerPeek/cache`. Nově:
  - nastavení `$XDG_CONFIG_HOME/LayerPeek` (výchozí `~/.config/LayerPeek`),
  - logy `$XDG_STATE_HOME/LayerPeek/logs` (výchozí `~/.local/state/LayerPeek/logs`, podsložka `logs` jako na Windows),
  - cache `$XDG_CACHE_HOME/LayerPeek` (výchozí `~/.cache/LayerPeek`).
  Proměnné `XDG_*` se respektují (prázdná nebo relativní hodnota = výchozí cesta, jak říká specifikace); ve Flatpaku je
  runtime přesměruje do `~/.var/app/io.github.pfoltynek.LayerPeek/` (T-268). Úprava v Core (`AppDataPaths`, čistá
  funkce s vstřikovaným prostředím, s testy), Windows a macOS beze změny; zapsat do `docs/architecture.md` (oddíl Linux
  a Logy). Migrace ze starých cest není potřeba (Linux zatím nebyl podporovaný).
- **Dokumentace:** `docs/prerequisites.md` – oddíl Linux (osnova z T-254) doplnit o skutečné balíčky pro Ubuntu/Debian
  a Fedoru a o ověřovací příkazy.

## Akceptační kritéria
- [x] `dotnet build` (Debug i Release) na Linuxu bez chyb a varování
- [x] `dotnet test` na Linuxu bez chyb; přeskočené testy mají `SkipReason` s důvodem „jen Windows“ / „jen macOS“
      nebo chybějícím nástrojem; seznam přeskočených skupin v poznámkách (fork: seznam v příloze T-253 forku)
- [x] `dotnet publish src/LayerPeek.App -c Release -r linux-x64` vytvoří AOT binárku bez varování trim/AOT; seznam
      knihoven z `ldd` a nejvyšší verze `GLIBC_` v poznámkách a v `docs/prerequisites.md` (fork: fork T-264: publish v kontejneru, kontrola glibc ve skriptu, závislosti v `docs/prerequisites.md`)
- [ ] AOT binárka se spustí na KDE Plasma (XWayland) a GNOME s AppIndicator: tray ikona, menu, Nastavení, Diagnostika,
      tiskárna ze simulátoru se sleduje (ručně → přesunout do T-270, pokud agent nemá přístup k ploše) (fork: fork: smoke test na Ubuntu 24.04 a Arch/CachyOS, Plasma na nativním Waylandu; XWayland jako výchozí viz T-254 otázka 3, ruční část → T-270)
- [x] Cesty dat podle XDG (`~/.config/LayerPeek`, `~/.local/state/LayerPeek/logs`, `~/.cache/LayerPeek`, respektují
      `XDG_CONFIG_HOME` / `XDG_STATE_HOME` / `XDG_CACHE_HOME`), s testy v `LayerPeek.Core.Tests` (fork: fork T-254, navíc `XDG_DATA_HOME` a `XDG_VIDEOS_DIR`)
- [ ] Headless testy rozložení na Linuxu běží s Inter; porovnání snímků se na Linuxu přeskočí se `SkipReason` (fork: odchylka: fork porovnává snímky proti sadě `Snapshots/linux/` z buildovacího kontejneru, viz T-254 otázka 10)
- [x] `docs/prerequisites.md` – oddíl Linux s balíčky a ověřením
- [x] `dotnet build` a `dotnet test` bez chyb a varování (na Linuxu; Windows build se nezmění)

## Otevřené otázky
1. ~~Složky dat na Linuxu: dnešní mapování .NET, nebo XDG Base Directory?~~ → **XDG**: nastavení `~/.config/LayerPeek`,
   logy `~/.local/state/LayerPeek/logs` (podsložka `logs` jako na Windows, upřesněno 2026-11-29), cache
   `~/.cache/LayerPeek`, respektovat `XDG_CONFIG_HOME` / `XDG_STATE_HOME` / `XDG_CACHE_HOME` (rozhodnuto 2026-11-29).
2. ~~Headless UI testy se snímky na Linuxu~~ → testy rozložení běží na Linuxu s Inter, porovnání pixelů / snímků se na
   Linuxu přeskočí (rozhodnuto 2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Základ vývoje, cesty podle XDG a Native AOT publish `linux-x64` jsou hotové ve forku (původní úkoly T-253 základ vývoje, T-254 cesty XDG a T-264 AOT publish v kontejneru Ubuntu 24.04). Otevřené zůstávají body závislé na rozhodnutí o odchylkách v T-254. Původní úkoly forku: T-253, T-254, T-264 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-253 (done)

> Linux – základ vývoje (platforma `linux`, prerekvizity, build a testy na Linuxu). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 1):** pravidla pro `platform: linux` schválena podle návrhu: úkoly
> `linux` se implementují a ověřují jen na Linuxu, žádný úkol `all`/`windows`/`macos` na nich nezávisí, sdílené úkoly
> `all` se smí dělat i na Linuxu, ruční ověření jde do sběrného úkolu T-270. CLAUDE.md upraví hlavní agent.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 2):** podporované distribuce (Fedora podporovaná není):
> Ubuntu – LTS 24.04 a 26.04 a nejnovější ne-LTS, každé ve variantě GNOME (Ubuntu) i KDE (Kubuntu); Debian – nejnovější
> stable, GNOME i KDE; Arch / CachyOS – KDE i GNOME (rolling, „edge“). Minimální glibc je 2.39 (Ubuntu 24.04; Ubuntu
> 22.04 bylo v prvním kole na seznamu a vypadlo, viz další rozhodnutí). Úplná ověřovací matice je v T-270.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-255 otázky 2):** **Ubuntu 22.04 se nepodporuje.** Podporované Ubuntu =
> LTS 24.04 a 26.04 + nejnovější ne-LTS (varianty GNOME i KDE/Kubuntu); minimální glibc **2.39** (Ubuntu 24.04); sdílený
> buildovací kontejner je **Ubuntu 24.04**. Důvod: standardní podpora 22.04 končí v dubnu 2027 a první vydání pro Linux
> vyjde až po dokončení celého rozpadu.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 3):** jen `linux-x64`; `linux-arm64` později jako samostatný úkol
> (zatím se nezakládá).

### Cíl
Umožnit vývoj LayerPeeku na Linuxu: `dotnet build` a `dotnet test` celého řešení na Linuxu bez chyb (kromě referenčních
snímků UI testů, které řeší T-260), zdokumentované prerekvizity. Je to první úkol rozpadu podpory Linuxu (T-255 až
T-275); ostatní linuxové úkoly na něm závisí. První vydání pro Linux vyjde až po dokončení celého rozpadu (rozhodnutí
uživatele 2026-11-28, viz T-266).

Výchozí stav (ověřeno 2026-11-28 na CachyOS x64, SDK 11.0.100 v `~/.dotnet`): `dotnet build -p:LayerPeekFFmpegEnabled=false`
projde s 0 chybami / 0 varováními; `dotnet test -p:LayerPeekFFmpegEnabled=false` má 11 629 testů, 158 selhává – 156 snímků
v `LayerPeek.App.UiTests` (chybí sada `Snapshots/linux/`, T-260) a 2 v `LayerPeek.App.Tests` `ThirdPartyLicensesTests`.
Bez FFmpeg na Linuxu je kamera vypnutá (`build/FFmpeg.targets` nemá větev pro Linux, T-256).

### Rozsah
- `tasks/README.md`: pravidla pro `platform: linux` a sběrný úkol T-270 jsou zapsaná (schváleno 2026-11-28); jen
  zkontrolovat, že odpovídají CLAUDE.md po úpravě hlavním agentem.
- `docs/prerequisites.md`: nový oddíl „Linux“ – instalace .NET SDK podle `global.json` (balíček distribuce bývá starší;
  per-user instalace přes `dotnet-install.sh` do `~/.dotnet` a `PATH`/`DOTNET_ROOT`), build bez FFmpeg
  (`-p:LayerPeekFFmpegEnabled=false`, dokud není T-256), co je potřeba pro běh Avalonie (Wayland/X11 knihovny,
  fontconfig, D-Bus sezení), Podman/Docker pro buildy vydání v kontejneru (T-255) a odkaz na T-255 pro Native AOT.
  Seznam balíčků pro podporované distribuce: Ubuntu/Kubuntu (24.04+), Debian stable, Arch/CachyOS.
- `ThirdPartyLicensesTests` (2 selhání): test bere sadu RID balíčků podle posledního restore hostitele. Přidat `linux-x64`
  mezi publikované RID v `ThirdPartyLicenses` a testu (záznam licence pro
  `runtime.linux-x64.Microsoft.DotNet.ILCompiler`), protože `linux-x64` bude publikovaný RID (T-255).
- **Sdílený buildovací kontejner** (rozhodnutí uživatele 2026-11-28, T-255 otázka 1: buildy v kontejneru od začátku):
  definice obrazu na základě `ubuntu:24.04` (glibc 2.39) v repozitáři (např. `build/linux/Containerfile`; název a
  umístění zdůvodnit v poznámkách) s .NET SDK podle `global.json`, nástroji pro Native AOT (`clang`, `zlib1g-dev`), nástroji
  pro build FFmpeg (T-256) a písmy potřebnými pro UI testy; skript, který v něm spustí `dotnet build`/`dotnet test`/
  `dotnet publish` nad pracovní kopií (Podman i Docker, bez root práv, kde to jde). Obraz používají T-260 (snímky), T-256
  (FFmpeg), T-255 (AOT publish) a T-265 (CI). Licence obsahu obrazu (balíčky Ubuntu) se nedistribuují s aplikací – zapsat.
- Projít testy, které na Linuxu jen tiše přeskakují nebo předpokládají Windows/macOS (FFmpeg, E2E, Pester), a zapsat do
  poznámek, co se na Linuxu nespouští a proč (podklad pro T-256, T-274).
- Ověřit, že aplikace na Linuxu vůbec nastartuje (`dotnet run --project src/LayerPeek.App` v testovacím režimu proti
  simulátoru `tools/PrusaSimulator` na 127.0.0.1) a zapsat pozorování (ikona v oznamovací oblasti, okna, chyby v logu) jako
  vstup pro T-260 až T-262. Nic z toho se v tomto úkolu neopravuje.

### Akceptační kritéria
- [x] `docs/prerequisites.md` má oddíl Linux s balíčky pro Ubuntu/Kubuntu, Debian a Arch/CachyOS; postup podle něj na
      čistém systému vede k úspěšnému `dotnet build` (Ubuntu 24.04 ověřeno kontejnerem, CachyOS hostitelem; čistý Debian
      a Arch → přesunuto do T-270)
- [x] `dotnet build -p:LayerPeekFFmpegEnabled=false` na Linuxu bez chyb a varování
- [x] `dotnet test -p:LayerPeekFFmpegEnabled=false` na Linuxu: jediná selhání jsou chybějící referenční snímky
      `Snapshots/linux/` (T-260); `ThirdPartyLicensesTests` projde na Linuxu i na Windows a macOS (CI) (Linux ověřen;
      část Windows → přesunuto do T-277, část macOS → přesunuto do T-278)
- [x] Buildovací kontejner (Ubuntu 24.04) existuje; `dotnet build` a `dotnet test -p:LayerPeekFFmpegEnabled=false` v něm
      projdou se stejným výsledkem jako na hostiteli (Podman i Docker) (Podman ověřen; část Docker → přesunuto do T-270)
- [x] Poznámky obsahují seznam testů/oblastí, které se na Linuxu přeskakují, a pozorování prvního startu aplikace
- [x] `dotnet build` a `dotnet test` na Windows bez chyb a varování (CI) (→ přesunuto do T-277)

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
- **Licence (2 selhání):** `linux-x64` přidán mezi publikované RID v `ThirdPartyLicensesTests.PublishedRuntimes`
  a do `ThirdPartyLicenses` (`Microsoft.AspNetCore.App.Runtime.linux-x64`, `runtime.linux-x64.Microsoft.DotNet.ILCompiler`
  – na Linuxu i kompilátor hostitele). Na Windows a macOS se záznamy `linux-x64` párují podle názvu jako dosud
  `win-arm64`.
- **Buildovací kontejner:** `build/linux/Containerfile` (Ubuntu 24.04, glibc 2.39; vedle `build/windows`
  a `build/macos`, kde jsou nástroje buildu FFmpeg, které ho budou používat) a `build/linux/container.sh` (Podman,
  jinak Docker; `LAYERPEEK_CONTAINER_ENGINE`, `--rebuild`, `--reset`). Obraz `localhost/layerpeek-build:ubuntu24.04-sdk<verze>`
  se sestaví při prvním spuštění se SDK podle `global.json`. Příkazy běží pod běžným uživatelem `build` (uid 10001):
  jako root by testy neúspěšného zápisu a práv k souborům prošly špatně a .NET potřebuje existující `~/.config`,
  `~/.local/share`, `~/.cache`. Do kontejneru se před každým spuštěním pošlou jako tar jen soubory, které zná git
  (sledované i necommitnuté, nové neignorované), a `rsync --delete` je srovná ve svazku `/work`; složka hostitele se
  nepřipojuje (žádné problémy s právy, ignorovanými soukromými složkami ani SELinuxem). `bin/`, `obj/`, `artifacts/`
  zůstávají ve svazku kontejneru – s hostitelem se nesdílí (jiné cesty v `project.assets.json`). Druhý svazek je cache
  NuGet; oba svazky patří jedné pracovní kopii (hash cesty). Balíčky Ubuntu v obrazu jsou jen nástroje buildu a s aplikací
  se nedistribuují.
- **`docs/prerequisites.md`:** nový oddíl „Linux“ (SDK přes `dotnet-install.sh` do `~/.dotnet`, knihovny .NET a Avalonie,
  balíčky pro Ubuntu/Kubuntu, Debian a Arch/CachyOS, Podman/Docker, kontejner). Na Linuxu je `LayerPeekFFmpegEnabled`
  vždy `false` (v `build/FFmpeg.targets` chybí větev, T-256), takže stačí `dotnet build` bez přepínače.
- **Nestabilní test:** `CameraTimelapseJpegExporterTests.OnlyOneExportRunsAtATime` selhal pod zátěží celé sady
  v kontejneru (`NullReferenceException` – druhý export už skončil a `Running` byl znovu `null`); samotný prošel 15×
  z 15. Test teď počká jen na export, který ještě běží.
- **Na Linuxu se přeskakuje** (běh 2026-11-28, 1 040 přeskočených z 11 629):
  - 450 – rozvržení se San Francisco (UI testy SystemFont, jen macOS);
  - 134 – nativní FFmpeg chybí (kamera, dekodér, nahrávky, timelapse; → T-256), 23 hardwarové dekódování (→ T-263);
  - 88 – snímky README (`LAYERPEEK_README_SCREENSHOTS=1`, na všech OS jen na požádání);
  - Windows: registr 23, Credential Manager 19, toasty a zástupci ~65, pojmenované mutexy/roury 11, spuštění exe 11,
    COM, DPI, okna, cesty, zámky souborů a další (desítky); macOS: Keychain 29, cesty 23, ikony menu 16, notifikace,
    Objective-C, CoreGraphics, ColorSync a další;
  - jednoinstanční transport: 9 kontrol vlastníka a práv socketu je jen pro macOS (→ T-261), dvouprocesový test
    transportu macOS 2;
  - Velopack 3 + instalační struktura 4 (→ T-266);
  - E2E: Edge (`msedge`) 16 (→ T-274: Chromium/Chrome z distribuce), `pwsh` 14 (Pester, `run-e2e.ps1`; → T-274);
  - na požádání: sweep detekce (`LAYERPEEK_DETECTION_SWEEP`) 4, `LAYERPEEK_E2E` (macOS) 4.
- **První start aplikace** (CachyOS, KDE Plasma 6 na Waylandu, testovací režim, simulátor se 2 tiskárnami):
  - aplikace nastartuje a běží (40 s bez pádu, jediný řádek logu „starting on CachyOS (X64)“);
  - Avalonia použije **X11 (XWayland)**: načte `libX11`/`libX11-xcb`, ne `libwayland-client` (`UsePlatformDetect`;
    nativní Wayland zapíná T-260);
  - ikona v oznamovací oblasti se zaregistruje přes StatusNotifierItem (`org.kde.StatusNotifierItem-<pid>-0`, menu přes
    dbusmenu `/net/avaloniaui/dbusmenu/…`), `IconName` je prázdné (ikona jako pixmapa), tooltip
    `[E2E] LayerPeek\nNo printer configured`;
  - s tiskárnami v `settings.json` monitoring běží: tooltip `Sim Core One: Invalid credentials` / `Sim offline:
    Offline` – heslo není kde vzít (`UnsupportedSecretStore`, testovací režim má úložiště v paměti jen na macOS a Windows
    prefix; → T-257), offline tiskárna je hlášená správně (v logu DBG s výjimkou `Connection reset by peer`);
  - okna (nastavení, diagnostika) nebyla otevřená – vstup pro T-260.
- **Výsledek 2026-11-28** (hostitel CachyOS i kontejner Ubuntu 24.04, `dotnet build` / `dotnet test` bez přepínače):
  build 0 chyb, 0 varování; 11 629 testů, 10 433 prošlo, 1 040 přeskočeno, 156 selhalo – všechna „no Linux reference
  image“ (T-260).
- Uzavřeno 2026-11-28: zbývající ověření přesunuto do T-270 (čistý Debian a Arch, skutečný Docker), T-277 (Windows)
  a T-278 (macOS) (rozhodnutí uživatele; T-277 a T-278 jsou plné kontroly větve před sloučením do `develop`).

## Příloha: původní úkol forku T-254 (done)

> Linux – umístění nastavení, dat, logů a mezipaměti (XDG Base Directory). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 1):** plné rozložení XDG – nastavení `$XDG_CONFIG_HOME/LayerPeek`
> (`~/.config`), data `$XDG_DATA_HOME/LayerPeek` (`~/.local/share`), mezipaměť `$XDG_CACHE_HOME/LayerPeek` (`~/.cache`),
> logy `$XDG_STATE_HOME/LayerPeek/logs` (`~/.local/state`). Bez migrace (na Linuxu zatím nejsou uživatelé).

### Cíl
Zavést, kde LayerPeek na Linuxu ukládá nastavení, data, logy a mezipaměť – dřív, než vyjde první linuxové sestavení.

Současný stav (`src/LayerPeek.Core/Settings/AppDataPaths.cs`): mimo macOS se používají `SpecialFolder.ApplicationData` a
`SpecialFolder.LocalApplicationData`, což na Linuxu .NET mapuje na `$XDG_CONFIG_HOME` (`~/.config`) a `$XDG_DATA_HOME`
(`~/.local/share`). Dnešní výsledek: nastavení i data v `~/.config/LayerPeek`, logy v `~/.local/share/LayerPeek/logs`,
mezipaměť v `~/.local/share/LayerPeek/cache`. Specifikace: https://specifications.freedesktop.org/basedir-spec/latest/.

### Rozsah
- `AppDataPaths`: linuxová větev (`OperatingSystem.IsLinux()`) podle rozhodnutí; proměnné `XDG_*` nenastavené nebo
  s relativní cestou → podle specifikace výchozí cesta pod `$HOME`.
- Rozdělit, co je „nastavení“ (`settings.json`) a co „data“ (`windows.json`, `update-state.json`, stav kamer, historie
  telemetrie…): dnes je vše v jedné datové složce (`GetDefaultDirectory`). Na Linuxu nastavení do `~/.config/LayerPeek`,
  ostatní data aplikace do `~/.local/share/LayerPeek`; Windows a macOS beze změny. Pokud by rozdělení vyžadovalo změnu
  rozhraní v Core, zapsat návrh do poznámek a držet ho za `AppDataPaths`/`AppEnvironment` (žádná logika OS mimo ně).
- Zkontrolovat ostatní místa, která skládají cesty podle OS: složka nahrávek kamery
  (`Core/Cameras/Recording/CameraRecordingFolders.cs`, `ICameraRecordingStorage.cs` – skrytí složky tečkou, volné místo na
  svazku), `AppEnvironment` (testovací datová složka), `LogFile` (název mutexu). Socket jediné instance řeší T-261
  (`$XDG_RUNTIME_DIR`). Výchozí složka nahrávek (`CameraRecordingFolders`, rozhodnutí uživatele 2026-11-03) je mimo
  Windows/macOS „složka videí uživatele nebo `~/Videos`“ přes `SpecialFolder.MyVideos`; ověřit, že na Linuxu respektuje
  `XDG_VIDEOS_DIR` z `~/.config/user-dirs.dirs` (lokalizovaný název, např. „Videa“), a pokrýt testem.
- Aktualizovat `docs/architecture.md` (oddíl Linux) a podklad pro uživatelskou příručku (T-269).

### Akceptační kritéria
- [x] Na Linuxu: nastavení v `$XDG_CONFIG_HOME/LayerPeek`, data v `$XDG_DATA_HOME/LayerPeek`, mezipaměť
      v `$XDG_CACHE_HOME/LayerPeek`, logy v `$XDG_STATE_HOME/LayerPeek/logs`; výchozí hodnoty bez proměnných i relativní
      hodnoty pokryté testy
- [x] Výchozí složka nahrávek na Linuxu odpovídá `XDG_VIDEOS_DIR` (náhrada `~/Videos`), pokryto testem
- [x] Windows a macOS cesty beze změny (stávající testy procházejí) (kód Windows/macOS beze změny; běh testů na nich →
      přesunuto do T-277 a T-278)
- [x] Testovací režim (`LAYERPEEK_TEST_DATA_DIR`) na Linuxu nesahá do skutečných složek uživatele
- [x] `docs/architecture.md` popisuje linuxové cesty
- [x] `dotnet build` a `dotnet test` bez chyb a varování (Linux, hostitel i kontejner: build 0/0; 11 648 testů,
      jediná selhání 156 chybějících snímků `Snapshots/linux/` z T-260)

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
- `Core/Settings/XdgDirectories` (nový): čisté funkce `BaseDirectory` (proměnná `XDG_*` jen jako absolutní cesta, jinak
  výchozí cesta pod `$HOME` podle specifikace) a `UserDirectory` (řádky `KEY="$HOME/…"` / `KEY="/…"` z `user-dirs.dirs`,
  poslední přiřazení vyhrává, hodnota rovná domovské složce = vypnutá složka → nic). Prostředí a obsah souboru dostávají
  jako vstup, takže testy nemění proměnné procesu.
- `AppDataPaths`: linuxové větve `GetDefaultDirectory` (`$XDG_DATA_HOME/LayerPeek`), nová `GetDefaultSettingsDirectory`
  (Linux `$XDG_CONFIG_HOME/LayerPeek`, jinde = datová složka), `GetDefaultLogDirectory` (`$XDG_STATE_HOME/LayerPeek/logs`),
  `GetDefaultCacheDirectory` (`$XDG_CACHE_HOME/LayerPeek`), testovatelná `LinuxDirectory(variable, environment, home)`.
- Rozdělení nastavení a dat bez nového rozhraní v Core: `AppEnvironment.SettingsDirectory()` (testovací režim = testovací
  složka) a `JsonSettingsStore` v composition rootu i v `CreateDefault` ji používají; všechno ostatní (`windows.json`,
  `camera-windows.json`, obrázky tiskáren, stav aktualizací, detekce, testovací úložiště hesel…) dál `DataDirectory()`.
  Obrázky tiskáren (`FilePrinterImageStore`) zůstávají v datové složce – na Windows/macOS tak dál leží vedle
  `settings.json`, na Linuxu jsou to uživatelská data v `~/.local/share`.
- Nahrávky: `CameraRecordingFolders.DefaultRoot` na Linuxu čte `$XDG_CONFIG_HOME/user-dirs.dirs` (`XDG_VIDEOS_DIR`,
  lokalizovaný název), jinak `~/Videos`; testovatelná `LinuxDefaultRoot(userDirs, home)`. Vlastní čtení místo
  `SpecialFolder.MyVideos`, které na Linuxu vrací prázdnou cestu, když složka zatím neexistuje.
- Bez změny: `ICameraRecordingStorage` (skrytí značky tečkou funguje na Linuxu jako na macOS, volné místo podle nejbližší
  existující složky), název mutexu logu (`LogFile`), socket jediné instance (T-261 ho přesune do `$XDG_RUNTIME_DIR`;
  dnes v datové složce, na Linuxu tedy nově v `~/.local/share/LayerPeek`).
- Bez migrace (rozhodnutí uživatele): dosavadní linuxová umístění (`~/.config/LayerPeek` pro vše, logy a mezipaměť
  v `~/.local/share/LayerPeek`) nikdo nepoužíval.
- Testy: `XdgDirectoriesTests` (nový), linuxové větve a výchozí/relativní hodnoty v `AppDataPathsTests`, složka videí
  v `CameraRecordingFoldersTests`, `SettingsDirectory` v `AppEnvironmentTests`; čisté funkce běží na všech OS.
- Windows a macOS: cesty se nemění (`GetDefaultSettingsDirectory` = `GetDefaultDirectory`); ověření stávajících testů na
  těch OS → T-277 / T-278.
- Podklad pro příručku (T-269): nastavení `~/.config/LayerPeek/settings.json`, data `~/.local/share/LayerPeek`, logy
  `~/.local/state/LayerPeek/logs`, mezipaměť `~/.cache/LayerPeek`, nahrávky ve složce Videa (podle `user-dirs.dirs`)
  `/LayerPeek`; proměnné `XDG_*` je přesměrují.
- Uzavřeno 2026-11-28: ověření na Windows a macOS přesunuto do T-277 a T-278.

## Příloha: původní úkol forku T-264 (done)

> Linux – Native AOT publish `linux-x64` v kontejneru Ubuntu 24.04 (glibc 2.39, AOT smoke test). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 1):** buildy pro Linux běží **v kontejneru od začátku** – lokální
> buildy vydání a, kde to jde, i CI – v kontejneru Ubuntu 24.04 (glibc 2.39), pro Native AOT i build FFmpeg. Podman nebo
> Docker se stává prerekvizitou Linuxu (`docs/prerequisites.md`). Důvod: glibc je kompatibilní jen dopředu; AOT i FFmpeg
> se linkují proti glibc buildovacího hostitele.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 2):** minimální glibc 2.39 (Ubuntu 24.04).

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-255 otázky 2 a T-255 otázek 1–2):** **Ubuntu 22.04 se nepodporuje.** Podporované Ubuntu =
> LTS 24.04 a 26.04 + nejnovější ne-LTS (varianty GNOME i KDE/Kubuntu); minimální glibc **2.39** (Ubuntu 24.04); sdílený
> buildovací kontejner je **Ubuntu 24.04**. Důvod: standardní podpora 22.04 končí v dubnu 2027 a první vydání pro Linux
> vyjde až po dokončení celého rozpadu.
> (V prvním kole 2026-11-28 to byl kontejner Ubuntu 22.04 a glibc 2.35.)

### Cíl
`dotnet publish src/LayerPeek.App -c Release -r linux-x64` vytvoří funkční binárku Native AOT bez varování trimu/AOT,
sestavenou v buildovacím kontejneru Ubuntu 24.04 (T-255) a spustitelnou na všech podporovaných distribucích (matice
v T-270). Dnes jsou publikované RID jen `win-x64`, `win-arm64` a `osx-arm64`.

### Rozsah
- `docs/prerequisites.md` Linux: Podman nebo Docker (build vydání v kontejneru) a pro nativní publish mimo kontejner
  nástroje pro Native AOT podle dokumentace .NET
  (https://learn.microsoft.com/dotnet/core/deploying/native-aot/#prerequisites: `clang`, `zlib` dev, na Ubuntu
  `sudo apt install clang zlib1g-dev` (Ubuntu i Debian), na Arch/CachyOS `clang zlib`), příkaz publish.
- Publish v buildovacím kontejneru (s FFmpeg z T-256) a běh
  publikované binárky: start, tray, Nastavení, Diagnostika, simulátor; `scripts/aot-smoke.ps1` na Linuxu (pwsh 7).
- **Základ glibc:** ověřit, že publikovaná binárka a všechny přibalené `.so` nevyžadují glibc novější než 2.39
  (`objdump -T | grep GLIBC_`); kontrola jako krok skriptu vydání (selže při novější verzi).
- Nativní závislosti publikované aplikace (`ldd`): Skia, HarfBuzz (z Avalonie), FFmpeg `.so`, `libwayland-client` (backend
  Wayland, T-260), `libX11`/`libICE`/`libSM` (volba X11), fontconfig – zapsat do poznámek jako podklad pro balení (T-266) a příručku (T-269).
- `ThirdPartyLicenses`: licence nativních knihoven přibalených v linuxovém publish (Skia, HarfBuzz – už jsou pro
  Windows/macOS?) ověřit pro Linux.
- `scripts/release-build.ps1`: RID `linux-x64` jako výchozí RID na Linuxu (vzor macOS: „výchozí RID tohoto OS“); publish
  spouští v buildovacím kontejneru (Podman, náhradně Docker); jen build, balení a nahrání řeší T-266.

### Akceptační kritéria
- [x] Publish `linux-x64` v buildovacím kontejneru Ubuntu 24.04 bez chyb a bez varování trimu/AOT
- [x] Binárka ani přibalené knihovny nevyžadují glibc > 2.39 (kontrola ve skriptu)
- [x] Publikovaná binárka nastartuje na Ubuntu 24.04 i na Arch/CachyOS, smoke test projde (ostatní kombinace matice →
      T-270) – CachyOS ověřen; Ubuntu 24.04 → přesunuto do T-270 (rozhodnutí uživatele 2026-11-29, VM z T-276)
- [x] Seznam nativních závislostí zapsaný v poznámkách a `docs/prerequisites.md`; Podman/Docker v prerekvizitách
- [x] `scripts/release-build.ps1` na Linuxu sestaví `linux-x64` (Pester testy skriptu doplněné, na Windows/macOS beze
      změny)
- [x] `dotnet build` a `dotnet test` bez chyb a varování

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)
- Rozhodnutí uživatele 2026-11-29: PowerShell 7 na vývojovém stroji jako dotnet global tool; start binárky na Ubuntu 24.04
  se ověří v T-270 / ve VM z T-276, ne v T-255.

### Poznámky k implementaci
Hotovo 2026-11-29 na M5 (CachyOS, KDE Plasma 6 Wayland), kontejner Ubuntu 24.04 (Podman).

**Skripty vydání (ReleaseTools.psm1, release-build.ps1, aot-smoke.ps1)**
- Tabulka RID: `linux-x64` (`Os = linux`, výchozí na Linuxu, `Uploadable = $false` s důvodem „T-266“). `Get-HostOs` vrací
  `linux`, `Get-HostRuntime` a `Test-RuntimeRunnable` znají předponu `linux`.
- `release-build.ps1` na Linuxu: build (Release, `-warnaserror`), testy a `dotnet publish -r linux-x64 -warnaserror` přes
  `build/linux/container.sh` (`Get-LinuxContainerBuildCommands`, publish do `artifacts/release/<verze>/publish/linux-x64`,
  vrácený přes `--export`), pak `Get-GlibcRequirementProblems` (objdump `-T` spustitelného souboru a všech `.so`; jen
  odkazy `*UND*` na `GLIBC_x.y`; novější než 2.39 = build selže) a smoke test na hostiteli. Kontrola nástrojů: Podman
  nebo Docker. Bez balení a podpisu: bez `-SkipFeedSignature` skript na Linuxu odmítne (feed až T-266); bez souborů
  v `dist/` se nepíše ani `SHA256SUMS-linux.txt`.
- `release.ps1` a `release-upload.ps1` na Linuxu odmítnou běžet (`Assert-ReleaseHostOs`, odkaz na T-266).
- `aot-smoke.ps1`: výchozí RID `linux-x64`; na Linuxu odsune a vrátí XDG složky aplikace (`$XDG_DATA_HOME`,
  `$XDG_STATE_HOME` s logy, `$XDG_CONFIG_HOME`, `$XDG_CACHE_HOME` + `/LayerPeek`, nikdy `LayerPeek.Build`).
- `build/linux/container.sh`: příkazy běží s `--init`. Bez něj `dotnet test` v kontejneru spadl („Error while reaping
  child“, .NET jako PID 1 sklízí cizí podřízené procesy).

**Ověření**
- `pwsh scripts/release-build.ps1 -SkipFeedSignature`: build v kontejneru bez varování, `dotnet test` v kontejneru
  11 623 testů, 0 selhalo; AOT publish bez varování trimu / AOT; glibc: 7 souborů, nejnovější potřebná 2.38 (≤ 2.39);
  smoke test na hostiteli PASSED; profil uživatele beze změny (XDG složky LayerPeek neexistovaly před ani po).
- Ruční běh publikované binárky (izolované `XDG_*_HOME`, bez `DOTNET_ROOT`) proti simulátoru: menu v panelu, okno
  kamery (software, obraz), Nastavení, Diagnostika; v logu žádné `WRN` / `ERR`.
- Velikosti: `LayerPeek` 43,9 MB, `libSkiaSharp.so` 11,2 MB, `libHarfBuzzSharp.so` 2,8 MB, FFmpeg 5,8 MB; navíc
  `LayerPeek.dbg` 87 MB a `*.pdb` (co jde do AppImage → T-266).

**Nativní závislosti** (podklad pro T-266 a T-269; tabulka i v `docs/prerequisites.md`, oddíl Linux): `NEEDED`
spustitelného souboru jen `libc.so.6`, `libm.so.6`, `ld-linux-x86-64.so.2`. Přibalené `libSkiaSharp.so` (ze systému
`libfontconfig.so.1`), `libHarfBuzzSharp.so`, FFmpeg (jen glibc). Za běhu přes `dlopen` (`/proc/<pid>/maps`):
`libwayland-client`, `libwayland-cursor`, `libwayland-egl`, `libxkbcommon`, `libEGL` + Mesa (Wayland), `libX11`,
`libX11-xcb`, `libxcb*` (X11 / EGL), `libicuuc` / `libicui18n` / `libicudata` (globalizace), `libssl.so.3`,
`libcrypto.so.3`, `libz.so.1`, `libfontconfig` (FreeType, Expat). `libdbus` ne (Tmds.DBus je spravovaný).

**Licence:** `ThirdPartyLicenses` už uvádí `SkiaSharp.NativeAssets.Linux` a `HarfBuzzSharp.NativeAssets.Linux`; společné
nativní licence (`skia-harfbuzz-native-notices.txt`) obsahují i FreeType, Expat, libpng a další knihovny linuxové
`libSkiaSharp.so`. Beze změny.

**Testy skriptů:** s nainstalovaným pwsh se na Linuxu poprvé spustily Pester testy (předtím přeskočené). Nové testy:
runtime `linux-x64`, `Assert-ReleaseHostOs`, příkazy kontejneru, `Get-LinuxContainerEngine` / kontrola nástrojů, glibc
(`Get-GlibcSymbolVersions`, `Get-GlibcRequirementProblems` s náhradním objdump), složky smoke testu na Linuxu. Úpravy
kvůli Linuxu: náhradní spustitelný soubor testu bundlu macOS má bit spuštění; bloky orchestrátoru, které spouštějí
vydání z „tohoto OS“, se na Linuxu přeskočí (Linux nic nevydává do T-266); test skutečného `CHANGELOG.md` se přeskočí
i podle datované sekce verze (klon bez tagů, např. fork). Výsledky na Linuxu: ReleaseTools 344 / 0 selhalo,
ReleaseOrchestrator 78 / 0, VerifyTools 110 / 0, windows-verify 3 / 0.

**Prostředí (uživatel, ne repozitář):** PowerShell 7.6.10 jako dotnet tool (7.7.0 na Linuxu padá na ETW knihovně
Windows), runtime .NET 10 do `~/.dotnet`, Pester 6.2.0. Zapsáno v `docs/prerequisites.md`.

**Mimo rozsah, zapsáno do T-266:** okna na Waylandu nemají ikonu (Avalonia `Window.Icon` na Waylandu ignoruje, ikonu
bere kompozitor z `.desktop` podle app-id); T-266 doplněn o `LayerPeek.MiniPreview.desktop`.

**Přesunuto do T-270:** start publikované binárky na Ubuntu 24.04 (M1) a M2–M4.
