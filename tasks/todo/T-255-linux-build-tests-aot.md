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
- [ ] `dotnet build` (Debug i Release) na Linuxu bez chyb a varování
- [ ] `dotnet test` na Linuxu bez chyb; přeskočené testy mají `SkipReason` s důvodem „jen Windows“ / „jen macOS“
      nebo chybějícím nástrojem; seznam přeskočených skupin v poznámkách
- [ ] `dotnet publish src/LayerPeek.App -c Release -r linux-x64` vytvoří AOT binárku bez varování trim/AOT; seznam
      knihoven z `ldd` a nejvyšší verze `GLIBC_` v poznámkách a v `docs/prerequisites.md`
- [ ] AOT binárka se spustí na KDE Plasma (XWayland) a GNOME s AppIndicator: tray ikona, menu, Nastavení, Diagnostika,
      tiskárna ze simulátoru se sleduje (ručně → přesunout do T-270, pokud agent nemá přístup k ploše)
- [ ] Cesty dat podle XDG (`~/.config/LayerPeek`, `~/.local/state/LayerPeek/logs`, `~/.cache/LayerPeek`, respektují
      `XDG_CONFIG_HOME` / `XDG_STATE_HOME` / `XDG_CACHE_HOME`), s testy v `LayerPeek.Core.Tests`
- [ ] Headless testy rozložení na Linuxu běží s Inter; porovnání snímků se na Linuxu přeskočí se `SkipReason`
- [ ] `docs/prerequisites.md` – oddíl Linux s balíčky a ověřením
- [ ] `dotnet build` a `dotnet test` bez chyb a varování (na Linuxu; Windows build se nezmění)

## Otevřené otázky
1. ~~Složky dat na Linuxu: dnešní mapování .NET, nebo XDG Base Directory?~~ → **XDG**: nastavení `~/.config/LayerPeek`,
   logy `~/.local/state/LayerPeek/logs` (podsložka `logs` jako na Windows, upřesněno 2026-11-29), cache
   `~/.cache/LayerPeek`, respektovat `XDG_CONFIG_HOME` / `XDG_STATE_HOME` / `XDG_CACHE_HOME` (rozhodnuto 2026-11-29).
2. ~~Headless UI testy se snímky na Linuxu~~ → testy rozložení běží na Linuxu s Inter, porovnání pixelů / snímků se na
   Linuxu přeskočí (rozhodnuto 2026-11-29).

## Poznámky k implementaci
(vyplní agent po dokončení)
