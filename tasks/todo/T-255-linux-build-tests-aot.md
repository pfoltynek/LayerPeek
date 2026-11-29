---
id: T-255
title: Linux – zelený build a testy, Native AOT publish `linux-x64` bez FFmpeg a cesty dat podle XDG (přípravný úkol, první na Linuxu)
status: todo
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
  - headless UI testy (`tests/LayerPeek.App.UiTests`, `LayerPeek.App.UiTests.SystemFont`) mají na Linuxu běžet; testy
    se systémovým písmem a porovnání snímků proti Windows / macOS předlohám – zjistit, co na Linuxu selže, a navrhnout
    (otázka 2);
  - testy webu přes proxy (`tests/LayerPeek.E2E.Tests`) s Microsoft Edge pro Linux (`microsoft-edge-stable`), bez Edge
    se přeskočí;
  - Pester testy skriptů (`pwsh` na Linuxu, `tests/LayerPeek.Scripts.Tests`) – opravit předpoklady cest a OS;
  - testy, které testují „jiný OS“ přes `OperatingSystem.IsWindows()` / `IsMacOS()` (fallbacky), mají na Linuxu
    projít a mít smysl (např. `InstanceTransports`, `ProcessUrlLauncher`, `FileRetry` s errno Linuxu).
- **Spuštění aplikace:** `dotnet run --project src/LayerPeek.App` i AOT binárka na KDE Plasma (Wayland session, tedy
  XWayland) a na GNOME s AppIndicator: ikona v tray, menu, okno Nastavení a Diagnostika se otevřou, přidání tiskárny
  ze simulátoru (`tools/PrusaSimulator`, bez hesla – hesla až T-257). Chyby nad rámec zapsat jako body do T-260 nebo jako
  nové úkoly.
- **Cesty dat (otázka 1):** dnes `AppDataPaths` na Linuxu: nastavení `SpecialFolder.ApplicationData` = `~/.config/LayerPeek`,
  logy `SpecialFolder.LocalApplicationData` = `~/.local/share/LayerPeek/logs`, cache `~/.local/share/LayerPeek/cache`.
  Podle rozhodnutí upravit (Core, `AppDataPaths`, s testy) a zapsat do `docs/architecture.md`.
- **Dokumentace:** `docs/prerequisites.md` – oddíl Linux (osnova z T-254) doplnit o skutečné balíčky pro Ubuntu/Debian
  a Fedoru a o ověřovací příkazy.

## Akceptační kritéria
- [ ] `dotnet build` (Debug i Release) na Linuxu bez chyb a varování
- [ ] `dotnet test` na Linuxu bez chyb; přeskočené testy mají `SkipReason` s důvodem „jen Windows“ / „jen macOS“
      nebo chybějícím nástrojem; seznam přeskočených skupin v poznámkách
- [ ] `dotnet publish src/LayerPeek.App -c Release -r linux-x64` vytvoří AOT binárku bez varování trim/AOT; seznam
      knihoven z `ldd` a nejvyšší verze `GLIBC_` v poznámkách a v `docs/prerequisites.md`
- [ ] AOT binárka se spustí na KDE Plasma (XWayland) a GNOME s AppIndicator: tray ikona, menu, Nastavení, Diagnostika,
      tiskárna ze simulátoru se sleduje (ručně → přesunout do T-270, pokud agent nemá přístup k ploše)
- [ ] Cesty dat podle odpovědi na otázku 1, s testy v `LayerPeek.Core.Tests`
- [ ] `docs/prerequisites.md` – oddíl Linux s balíčky a ověřením
- [ ] `dotnet build` a `dotnet test` bez chyb a varování (na Linuxu; Windows build se nezmění)

## Otevřené otázky
1. **Složky dat na Linuxu:** ponechat dnešní mapování .NET (`~/.config/LayerPeek` nastavení, `~/.local/share/LayerPeek/logs`
   a `.../cache`), nebo se držet XDG Base Directory (https://specifications.freedesktop.org/basedir-spec/latest/):
   logy do `$XDG_STATE_HOME/LayerPeek/logs` (`~/.local/state`), cache do `$XDG_CACHE_HOME/LayerPeek` (`~/.cache`)?
   (Ve Flatpaku se `XDG_*` přesměrují do `~/.var/app/<id>/`, T-268.)
2. **Headless UI testy se snímky na Linuxu:** pokud se snímky / rozložení se systémovým písmem na Linuxu liší, mají se
   (a) přeskočit mimo Windows / macOS, (b) mít vlastní předlohy pro Linux, nebo (c) běžet jen s přibaleným Inter
   (souvisí s otázkou písma v T-260)?

## Poznámky k implementaci
(vyplní agent po dokončení)
