---
id: T-267
title: CI – Linux v GitHub Actions (minimum Ubuntu 24.04 a edge Arch: build, testy, AOT publish `linux-x64`)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-253, T-255, T-264]
---

> **Rozhodnutí uživatele 2026-11-28 (T-267 otázka 2, runner):** **několik linuxových úloh** (matice): **minimum** =
> Ubuntu 24.04 (kontejner `ubuntu:24.04` nebo runner `ubuntu-24.04`; původně 22.04, změněno stejného dne po vypuštění
> Ubuntu 22.04 – T-253) a **edge** = Arch
> (kontejner `archlinux:latest`).

> **Rozhodnutí uživatele 2026-11-28 (T-267 otázka 1):** linuxové úlohy jsou nejdřív informativní, po stabilizaci se stanou
> součástí povinné kontroly `CI result`.

> **Rozhodnutí uživatele 2026-11-28 (T-264 otázka 1, T-255 otázka 2):** buildy v kontejneru Ubuntu 24.04 i na CI, kde to
> jde; referenční snímky UI Linuxu vznikají na obrazu CI a lokálně ve stejném obrazu.

## Cíl
Workflow `.github/workflows/ci.yml` (T-218) dnes sestavuje, testuje a publikuje na Windows a macOS; běžci `ubuntu-24.04`
slouží jen úlohám `changes` a `result`. Linux má mít stejné hlídání regresí na nejstarší podporované distribuci (glibc
2.39) i na nejnovější (Arch).

## Rozsah
- Úloha **linux-minimum**: v buildovacím obrazu z T-253 (Ubuntu 24.04; přednostně stejný obraz jako lokálně, sestavený
  z definice v repozitáři, nebo `ubuntu:24.04` + stejné kroky přípravy) – restore, build, `dotnet test` (včetně snímků
  `Snapshots/linux/` z T-255), AOT publish `linux-x64` s kontrolou glibc ≤ 2.39 (T-264), nahrání výsledků testů a rozdílů
  snímků jako u ostatních OS.
- Úloha **linux-edge**: kontejner `archlinux:latest` – restore, build, `dotnet test` (snímky Linuxu se tu porovnávají jen
  pokud jsou s obrazem Arch shodné; jinak se přeskakují s důvodem – snímky jsou vázané na obraz minimum), AOT publish
  (artefakt se nevydává, jen kontrola, že build na nejnovějších nástrojích projde).
- Cache FFmpeg (klíč s `build/linux/build-ffmpeg.sh` a obrazem; T-262).
- Úlohy jsou informativní (`continue-on-error` nebo mimo `needs` úlohy `result`); připravit jednoduché přepnutí na povinné
  a podmínku „stabilní“ (např. N po sobě jdoucích zelených běhů na `develop`) zapsat do poznámek.
- Zařazení do klasifikace změn (`changes`), doba běhu a souběh testů (zkušenosti T-245 až T-247) do poznámek.

## Akceptační kritéria
- [ ] Úlohy linux-minimum (Ubuntu 24.04) a linux-edge (Arch) projdou na `develop` (build, testy, AOT publish) bez
      varování
- [ ] Snímky UI Linuxu na úloze minimum odpovídají sadě vygenerované lokálně ve stejném obrazu (T-255)
- [ ] Selhání testu na Linuxu je vidět ve výsledku CI s nahranými výsledky / rozdíly snímků
- [ ] Linuxové úlohy zatím neblokují `CI result`; přepnutí na povinné popsané
- [ ] `docs/` popis CI (pokud existuje) doplněn
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
