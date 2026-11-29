---
id: T-265
title: CI – job Linux v GitHub Actions (build, testy bez E2E, Native AOT publish `linux-x64` a `linux-arm64`)
status: todo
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
- [ ] Job Linux x64 na GitHubu zelený: build Release + Debug, testy (bez E2E prohlížeče, alokační zvlášť), AOT publish
      `linux-x64` s FFmpeg
- [ ] Job běží na `ubuntu-24.04` v obrazu kontejneru Ubuntu 22.04 shodném s buildem vydání
- [ ] Křížový publish `linux-arm64` + kontrola architektury ELF (AArch64) binárky i `.so`
- [ ] Integrační testy Secret Service a notifikací běží pod `dbus-run-session` s `gnome-keyring` (ne skip)
- [ ] `CI result` závisí na nových jobech; studený a teplý čas běhu v poznámkách
- [ ] `docs/prerequisites.md` – oddíl CI aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování (lokálně na Linuxu)

## Otevřené otázky
1. ~~Runner x64~~ → `ubuntu-24.04` se stejným obrazem kontejneru Ubuntu 22.04 jako vydání (rozhodnuto 2026-11-29).
2. ~~Integrační testy Secret Service / notifikací v CI~~ → spouštět pod `dbus-run-session` (+ `gnome-keyring`
   v kontejneru) (rozhodnuto 2026-11-29).

## Poznámky k implementaci
(vyplní agent po dokončení)
