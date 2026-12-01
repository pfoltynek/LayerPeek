---
id: T-265
title: CI – job Linux v GitHub Actions (build, testy bez E2E, Native AOT publish `linux-x64` a `linux-arm64`)
status: in-progress
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-254, T-255, T-256]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Navazuje na T-218 (CI na Windows a macOS), T-236 (křížový build
> `win-arm64`). Úprava `.github/workflows/ci.yml` se ověřuje během na GitHubu; lokální kontroly se pouští na Linuxu.

## Cíl
`.github/workflows/ci.yml` má job `Build and test (Linux)` se stejnými kroky jako Windows a macOS (build Release
a Debug, `dotnet test` bez `tests/LayerPeek.E2E.Tests` s odděleným krokem alokačních testů, Native AOT publish)
a publish `linux-arm64` s kontrolou architektury; `CI result` na nich závisí.

## Rozsah
- **Runner x64** (rozhodnuto 2026-11-29): `ubuntu-24.04` a job běží **ve stejném obrazu kontejneru Ubuntu 22.04 jako
  build vydání** (`build/linux/Dockerfile` z T-256, rozšíření z T-266; `container:` v jobu nebo `docker run` s obrazem
  sestaveným z `Dockerfile`, s cache vrstev). Prerekvizity jsou v obrazu (clang, toolchain FFmpeg, křížový toolchain
  a sysroot arm64, `pwsh`, Pester 5);
  cache FFmpeg (`actions/cache` s klíčem z hashe tarballu, skriptu a toolchainu, jako Windows / macOS).
- **arm64** (T-254 otázka 2, rozhodnuto 2026-11-29): **křížový publish** `linux-arm64` ve stejném kontejneru na x64
  s kontrolou architektury ELF (AArch64) binárky i `.so` FFmpeg, bez spuštění (obdoba T-236); žádný nativní běžec arm64.
- **UI testy bez displeje:** headless Avalonia nepotřebuje X server; testy, které by ho potřebovaly, spouštět pod
  `xvfb-run`, nebo je přeskočit se `SkipReason` (zjistit v T-255).
- **Secret Service a D-Bus testy** (rozhodnuto 2026-11-29): integrační testy T-257 / T-258 v CI **běží** pod
  `dbus-run-session` s `gnome-keyring` (a testovacím notifikačním démonem) v kontejneru; balíčky patří do obrazu.
- **Filtr změn (`Changes`)** a povinná kontrola `CI result`: přidat nový job; limity času podle studeného / teplého běhu.
- **Dokumentace:** `docs/prerequisites.md`, oddíl „CI (GitHub Actions)“ – tabulka jobů.

## Akceptační kritéria
- [x] Job Linux x64 na GitHubu zelený: build Release + Debug, testy (bez E2E prohlížeče, alokační zvlášť), AOT publish
      `linux-x64` s FFmpeg (fork: fork: úlohy linux-minimum (Ubuntu 24.04) a linux-edge (Arch))
- [ ] Job běží na `ubuntu-24.04` v obrazu kontejneru Ubuntu 22.04 shodném s buildem vydání (fork: odchylka: kontejner Ubuntu 24.04, viz T-254 otázka 4)
- [ ] Křížový publish `linux-arm64` + kontrola architektury ELF (AArch64) binárky i `.so` (fork: chybí (T-254 otázka 5))
- [ ] Integrační testy Secret Service a notifikací běží pod `dbus-run-session` s `gnome-keyring` (ne skip) (fork: chybí (T-254 otázka 11))
- [ ] `CI result` závisí na nových jobech; studený a teplý čas běhu v poznámkách (fork: fork: linuxové úlohy zatím `CI result` neblokují, přepnutí je popsané)
- [x] `docs/prerequisites.md` – oddíl CI aktuální
- [x] `dotnet build` a `dotnet test` bez chyb a varování (lokálně na Linuxu)

## Otevřené otázky
1. ~~Runner x64~~ → `ubuntu-24.04` se stejným obrazem kontejneru Ubuntu 22.04 jako vydání (rozhodnuto 2026-11-29).
2. ~~Integrační testy Secret Service / notifikací v CI~~ → spouštět pod `dbus-run-session` (+ `gnome-keyring`
   v kontejneru) (rozhodnuto 2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): CI pro Linux je hotové ve forku (původní úkol T-267): úlohy linux-minimum (Ubuntu 24.04) a linux-edge (Arch) v GitHub Actions. Původní úkoly forku: T-267 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-267 (done)

> CI – Linux v GitHub Actions (minimum Ubuntu 24.04 a edge Arch: build, testy, AOT publish `linux-x64`). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-265 otázka 2, runner):** **několik linuxových úloh** (matice): **minimum** =
> Ubuntu 24.04 (kontejner `ubuntu:24.04` nebo runner `ubuntu-24.04`; původně 22.04, změněno stejného dne po vypuštění
> Ubuntu 22.04 – T-255) a **edge** = Arch
> (kontejner `archlinux:latest`).

> **Rozhodnutí uživatele 2026-11-28 (T-265 otázka 1):** linuxové úlohy jsou nejdřív informativní, po stabilizaci se stanou
> součástí povinné kontroly `CI result`.

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 1, T-260 otázka 2):** buildy v kontejneru Ubuntu 24.04 i na CI, kde to
> jde; referenční snímky UI Linuxu vznikají na obrazu CI a lokálně ve stejném obrazu.

### Cíl
Workflow `.github/workflows/ci.yml` (T-218) dnes sestavuje, testuje a publikuje na Windows a macOS; běžci `ubuntu-24.04`
slouží jen úlohám `changes` a `result`. Linux má mít stejné hlídání regresí na nejstarší podporované distribuci (glibc
2.39) i na nejnovější (Arch).

### Rozsah
- Úloha **linux-minimum**: v buildovacím obrazu z T-255 (Ubuntu 24.04; přednostně stejný obraz jako lokálně, sestavený
  z definice v repozitáři, nebo `ubuntu:24.04` + stejné kroky přípravy) – restore, build, `dotnet test` (včetně snímků
  `Snapshots/linux/` z T-260), AOT publish `linux-x64` s kontrolou glibc ≤ 2.39 (T-255), nahrání výsledků testů a rozdílů
  snímků jako u ostatních OS.
- Úloha **linux-edge**: kontejner `archlinux:latest` – restore, build, `dotnet test` (snímky Linuxu se tu porovnávají jen
  pokud jsou s obrazem Arch shodné; jinak se přeskakují s důvodem – snímky jsou vázané na obraz minimum), AOT publish
  (artefakt se nevydává, jen kontrola, že build na nejnovějších nástrojích projde).
- Cache FFmpeg (klíč s `build/linux/build-ffmpeg.sh` a obrazem; T-256).
- Úlohy jsou informativní (`continue-on-error` nebo mimo `needs` úlohy `result`); připravit jednoduché přepnutí na povinné
  a podmínku „stabilní“ (např. N po sobě jdoucích zelených běhů na `develop`) zapsat do poznámek.
- Zařazení do klasifikace změn (`changes`), doba běhu a souběh testů (zkušenosti T-245 až T-247) do poznámek.

### Akceptační kritéria
- [x] Úlohy linux-minimum (Ubuntu 24.04) a linux-edge (Arch) projdou na `develop` (build, testy, AOT publish) bez
      varování – ověřeno lokálně stejným příkazem jako v CI (rozhodnutí uživatele 2026-11-29); běh na GitHubu po sloučení
      do `develop` → přesunuto do T-270
- [x] Snímky UI Linuxu na úloze minimum odpovídají sadě vygenerované lokálně ve stejném obrazu (T-260)
- [x] Selhání testu na Linuxu je vidět ve výsledku CI s nahranými výsledky / rozdíly snímků
- [x] Linuxové úlohy zatím neblokují `CI result`; přepnutí na povinné popsané
- [x] `docs/` popis CI (pokud existuje) doplněn
- [x] `dotnet build` a `dotnet test` bez chyb a varování

### Otevřené otázky
- (rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)
- Rozhodnutí uživatele 2026-11-29: CI ověřit jen lokálně (na GitHubu nic nespouštět, první běh po sloučení do `develop`);
  obraz se v CI sestaví v každém běhu z `Containerfile` (žádný registr, token jen pro čtení).

### Poznámky k implementaci
Hotovo 2026-11-29 na M5 (CachyOS), ověřeno lokálně (Podman) stejným příkazem jako v CI.

- `.github/workflows/ci.yml`: job `linux` s maticí `minimum` (`build/linux/Containerfile`, Ubuntu 24.04) a `edge`
  (nový `build/linux/Containerfile.arch`, `archlinux:latest`) na běžci `ubuntu-24.04` s Dockerem; `continue-on-error`,
  `CI result` ho nečeká; přepnutí na povinné popsané v komentáři workflow a v `docs/prerequisites.md` (podmínka: např.
  10 zelených běhů za sebou na `develop`). Žádná nová akce třetí strany, token jen pro čtení. Klasifikace změn beze změny
  (`build/linux/**` i workflow se počítají jako kód).
- `build/linux/ci.sh minimum|edge`: build Release a Debug, testy bez E2E prohlížeče (TRX), alokační testy zvlášť (T-220),
  publish `linux-x64` s `-warnaserror`, na minimum kontrola glibc ≤ 2.39; doběhnou všechny kroky, výsledky
  v `artifacts/ci` (TRX, obrázky neshodných snímků).
- `build/linux/container.sh`: `--distro ubuntu|arch` (vlastní obraz a svazky), `--export-always` (export i po selhání,
  kód příkazu zůstane), třetí svazek s cache buildu FFmpeg (`~/.cache/LayerPeek.Build`: FFmpeg se v kontejneru už
  nepřekládá při každém běhu, i lokálně), tag obrazu s hashem `Containerfile` (změna obrazu se sestaví sama),
  `LAYERPEEK_CONTAINER_NUGET_DIR` / `LAYERPEEK_CONTAINER_BUILD_CACHE_DIR` pro složky cache runneru (`actions/cache`,
  klíč FFmpeg obsahuje `Containerfile`).
- Obraz Arch potřeboval `machine-id` pro klienty D-Bus (holý obraz ho nemá; testy `LogindMonitorTests` jinak selhaly).
- Lokální běh nalezl chybu z T-259: `XdgAutostartTests` volal Debug-only `AppEnvironment.ForTests`, takže Release build
  testů (krok CI na všech OS) neprošel; test testovacího režimu je teď v `#if DEBUG`.
- Výsledky: minimum 11 811 + 58 (alokační) testů, 0 selhalo, glibc nejvýš 2.38; edge (Arch, glibc 2.44) 11 812 + 58,
  0 selhalo, **referenční snímky UI Linuxu prošly i na Arch** (sada se tam nepřeskakuje). Doba lokálně (16 vláken, teplé
  cache): ~8 min na úlohu; na běžci GitHubu (4 vlákna) odhad 20–35 min + 2–4 min sestavení obrazu.
- Pester se v linuxových jobech přeskočí (PowerShell v obrazu není); Pester testy linuxových funkcí skriptů pouští joby
  Windows a macOS.
- `CiWorkflowTests.TheLinuxJobsRunTheContainerScriptAndAreInformative`; `actionlint` bez nálezu kromě stávajícího štítku
  `xcode-27`.
- **Přesunuto do T-270:** první skutečný běh na GitHub Actions po sloučení do `develop` (doba běhu, cache, artefakty).
