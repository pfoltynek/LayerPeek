---
id: T-253
title: Linux – základ vývoje (platforma `linux`, prerekvizity, build a testy na Linuxu)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: []
---

> **Rozhodnutí uživatele 2026-11-28 (T-253 otázka 1):** pravidla pro `platform: linux` schválena podle návrhu: úkoly
> `linux` se implementují a ověřují jen na Linuxu, žádný úkol `all`/`windows`/`macos` na nich nezávisí, sdílené úkoly
> `all` se smí dělat i na Linuxu, ruční ověření jde do sběrného úkolu T-270. CLAUDE.md upraví hlavní agent.

> **Rozhodnutí uživatele 2026-11-28 (T-253 otázka 2):** podporované distribuce (Fedora podporovaná není):
> Ubuntu – LTS 24.04 a 26.04 a nejnovější ne-LTS, každé ve variantě GNOME (Ubuntu) i KDE (Kubuntu); Debian – nejnovější
> stable, GNOME i KDE; Arch / CachyOS – KDE i GNOME (rolling, „edge“). Minimální glibc je 2.39 (Ubuntu 24.04; Ubuntu
> 22.04 bylo v prvním kole na seznamu a vypadlo, viz další rozhodnutí). Úplná ověřovací matice je v T-270.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-253 otázky 2):** **Ubuntu 22.04 se nepodporuje.** Podporované Ubuntu =
> LTS 24.04 a 26.04 + nejnovější ne-LTS (varianty GNOME i KDE/Kubuntu); minimální glibc **2.39** (Ubuntu 24.04); sdílený
> buildovací kontejner je **Ubuntu 24.04**. Důvod: standardní podpora 22.04 končí v dubnu 2027 a první vydání pro Linux
> vyjde až po dokončení celého rozpadu.

> **Rozhodnutí uživatele 2026-11-28 (T-253 otázka 3):** jen `linux-x64`; `linux-arm64` později jako samostatný úkol
> (zatím se nezakládá).

## Cíl
Umožnit vývoj LayerPeeku na Linuxu: `dotnet build` a `dotnet test` celého řešení na Linuxu bez chyb (kromě referenčních
snímků UI testů, které řeší T-255), zdokumentované prerekvizity. Je to první úkol rozpadu podpory Linuxu (T-253 až
T-271); ostatní linuxové úkoly na něm závisí. První vydání pro Linux vyjde až po dokončení celého rozpadu (rozhodnutí
uživatele 2026-11-28, viz T-265).

Výchozí stav (ověřeno 2026-11-28 na CachyOS x64, SDK 11.0.100 v `~/.dotnet`): `dotnet build -p:LayerPeekFFmpegEnabled=false`
projde s 0 chybami / 0 varováními; `dotnet test -p:LayerPeekFFmpegEnabled=false` má 11 629 testů, 158 selhává – 156 snímků
v `LayerPeek.App.UiTests` (chybí sada `Snapshots/linux/`, T-255) a 2 v `LayerPeek.App.Tests` `ThirdPartyLicensesTests`.
Bez FFmpeg na Linuxu je kamera vypnutá (`build/FFmpeg.targets` nemá větev pro Linux, T-262).

## Rozsah
- `tasks/README.md`: pravidla pro `platform: linux` a sběrný úkol T-270 jsou zapsaná (schváleno 2026-11-28); jen
  zkontrolovat, že odpovídají CLAUDE.md po úpravě hlavním agentem.
- `docs/prerequisites.md`: nový oddíl „Linux“ – instalace .NET SDK podle `global.json` (balíček distribuce bývá starší;
  per-user instalace přes `dotnet-install.sh` do `~/.dotnet` a `PATH`/`DOTNET_ROOT`), build bez FFmpeg
  (`-p:LayerPeekFFmpegEnabled=false`, dokud není T-262), co je potřeba pro běh Avalonie (Wayland/X11 knihovny,
  fontconfig, D-Bus sezení), Podman/Docker pro buildy vydání v kontejneru (T-264) a odkaz na T-264 pro Native AOT.
  Seznam balíčků pro podporované distribuce: Ubuntu/Kubuntu (24.04+), Debian stable, Arch/CachyOS.
- `ThirdPartyLicensesTests` (2 selhání): test bere sadu RID balíčků podle posledního restore hostitele. Přidat `linux-x64`
  mezi publikované RID v `ThirdPartyLicenses` a testu (záznam licence pro
  `runtime.linux-x64.Microsoft.DotNet.ILCompiler`), protože `linux-x64` bude publikovaný RID (T-264).
- **Sdílený buildovací kontejner** (rozhodnutí uživatele 2026-11-28, T-264 otázka 1: buildy v kontejneru od začátku):
  definice obrazu na základě `ubuntu:24.04` (glibc 2.39) v repozitáři (např. `build/linux/Containerfile`; název a
  umístění zdůvodnit v poznámkách) s .NET SDK podle `global.json`, nástroji pro Native AOT (`clang`, `zlib1g-dev`), nástroji
  pro build FFmpeg (T-262) a písmy potřebnými pro UI testy; skript, který v něm spustí `dotnet build`/`dotnet test`/
  `dotnet publish` nad pracovní kopií (Podman i Docker, bez root práv, kde to jde). Obraz používají T-255 (snímky), T-262
  (FFmpeg), T-264 (AOT publish) a T-267 (CI). Licence obsahu obrazu (balíčky Ubuntu) se nedistribuují s aplikací – zapsat.
- Projít testy, které na Linuxu jen tiše přeskakují nebo předpokládají Windows/macOS (FFmpeg, E2E, Pester), a zapsat do
  poznámek, co se na Linuxu nespouští a proč (podklad pro T-262, T-268).
- Ověřit, že aplikace na Linuxu vůbec nastartuje (`dotnet run --project src/LayerPeek.App` v testovacím režimu proti
  simulátoru `tools/PrusaSimulator` na 127.0.0.1) a zapsat pozorování (ikona v oznamovací oblasti, okna, chyby v logu) jako
  vstup pro T-256 až T-261. Nic z toho se v tomto úkolu neopravuje.

## Akceptační kritéria
- [ ] `docs/prerequisites.md` má oddíl Linux s balíčky pro Ubuntu/Kubuntu, Debian a Arch/CachyOS; postup podle něj na
      čistém systému vede k úspěšnému `dotnet build`
- [ ] `dotnet build -p:LayerPeekFFmpegEnabled=false` na Linuxu bez chyb a varování
- [ ] `dotnet test -p:LayerPeekFFmpegEnabled=false` na Linuxu: jediná selhání jsou chybějící referenční snímky
      `Snapshots/linux/` (T-255); `ThirdPartyLicensesTests` projde na Linuxu i na Windows a macOS (CI)
- [ ] Buildovací kontejner (Ubuntu 24.04) existuje; `dotnet build` a `dotnet test -p:LayerPeekFFmpegEnabled=false` v něm
      projdou se stejným výsledkem jako na hostiteli (Podman i Docker)
- [ ] Poznámky obsahují seznam testů/oblastí, které se na Linuxu přeskakují, a pozorování prvního startu aplikace
- [ ] `dotnet build` a `dotnet test` na Windows bez chyb a varování (CI)

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
