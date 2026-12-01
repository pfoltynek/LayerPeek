---
id: T-255
title: Linux – základ vývoje (platforma `linux`, prerekvizity, build a testy na Linuxu)
status: done
owner: qa-reviewer
priority: P2
platform: linux
depends_on: []
---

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

## Cíl
Umožnit vývoj LayerPeeku na Linuxu: `dotnet build` a `dotnet test` celého řešení na Linuxu bez chyb (kromě referenčních
snímků UI testů, které řeší T-260), zdokumentované prerekvizity. Je to první úkol rozpadu podpory Linuxu (T-255 až
T-275); ostatní linuxové úkoly na něm závisí. První vydání pro Linux vyjde až po dokončení celého rozpadu (rozhodnutí
uživatele 2026-11-28, viz T-266).

Výchozí stav (ověřeno 2026-11-28 na CachyOS x64, SDK 11.0.100 v `~/.dotnet`): `dotnet build -p:LayerPeekFFmpegEnabled=false`
projde s 0 chybami / 0 varováními; `dotnet test -p:LayerPeekFFmpegEnabled=false` má 11 629 testů, 158 selhává – 156 snímků
v `LayerPeek.App.UiTests` (chybí sada `Snapshots/linux/`, T-260) a 2 v `LayerPeek.App.Tests` `ThirdPartyLicensesTests`.
Bez FFmpeg na Linuxu je kamera vypnutá (`build/FFmpeg.targets` nemá větev pro Linux, T-256).

## Rozsah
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

## Akceptační kritéria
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

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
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
  - okna (nastavení, diagnostika) nebyla otevřená – vstup pro T-260 a T-260.
- **Výsledek 2026-11-28** (hostitel CachyOS i kontejner Ubuntu 24.04, `dotnet build` / `dotnet test` bez přepínače):
  build 0 chyb, 0 varování; 11 629 testů, 10 433 prošlo, 1 040 přeskočeno, 156 selhalo – všechna „no Linux reference
  image“ (T-260).
- Uzavřeno 2026-11-28: zbývající ověření přesunuto do T-270 (čistý Debian a Arch, skutečný Docker), T-277 (Windows)
  a T-278 (macOS) (rozhodnutí uživatele; T-277 a T-278 jsou plné kontroly větve před sloučením do `develop`).
