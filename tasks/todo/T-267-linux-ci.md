---
id: T-267
title: CI – Linux v GitHub Actions (build, testy, AOT publish `linux-x64`)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-253, T-255, T-264]
---

## Cíl
Workflow `.github/workflows/ci.yml` (T-218) dnes sestavuje, testuje a publikuje na Windows a macOS; běžci `ubuntu-24.04`
slouží jen úlohám `changes` a `result`. Linux má mít stejné hlídání regresí, aby změny ze sdílených úkolů nerozbily
linuxové sestavení.

## Rozsah
- Nový řádek matice (`os`, `rid: linux-x64`, skript FFmpeg) v úloze `build`: restore, build, `dotnet test`
  (včetně snímků `Snapshots/linux/` z T-255), AOT publish, nahrání výsledků testů a rozdílů snímků jako u ostatních OS.
- Cache FFmpeg (klíč s `build/linux/build-ffmpeg.sh`, jen až je T-262 hotový; do té doby `-p:LayerPeekFFmpegEnabled=false`).
- Instalace prerekvizit na runneru (`clang`, `zlib1g-dev`, nástroje FFmpeg, D-Bus sezení / Xvfb jen pokud jej testy
  potřebují – headless testy Avalonie displej nepotřebují).
- Zařazení do povinné kontroly `CI result` (otázka 1) a do klasifikace změn (`changes`).
- Doba běhu a souběh testů (zkušenosti T-245 až T-247) zapsat do poznámek.

## Akceptační kritéria
- [ ] Linuxová úloha CI projde na `develop` (build, testy, AOT publish) bez varování
- [ ] Selhání testu na Linuxu je vidět ve výsledku CI s nahranými výsledky / rozdíly snímků
- [ ] Zařazení do `CI result` podle rozhodnutí (otázka 1)
- [ ] `docs/` popis CI (pokud existuje) doplněn
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Povinná kontrola** – má linuxová úloha blokovat sloučení (součást `CI result`), nebo jen informovat? **Doporučení:**
   nejdřív informativní, po stabilizaci snímků povinná.
2. **Runner** – `ubuntu-24.04` (aktuální LTS) nebo `ubuntu-22.04` (starší glibc, souvisí s T-264 otázkou 1)? Veřejný repozitář
   má hostované runnery zdarma. **Doporučení:** `ubuntu-24.04` pro testy; pokud se vydání sestavuje na CI, publish
   v kontejneru se starší glibc.

## Poznámky k implementaci
(vyplní agent po dokončení)
