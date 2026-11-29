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
- **Runner x64:** `ubuntu-22.04` (glibc 2.35 = cílová minimální verze, T-254) nebo `ubuntu-24.04` s kontejnerem Ubuntu
  22.04 – otázka 1. Instalace prerekvizit z `docs/prerequisites.md` (clang, toolchain FFmpeg, `pwsh`, Pester 5);
  cache FFmpeg (`actions/cache` s klíčem z hashe tarballu, skriptu a toolchainu, jako Windows / macOS).
- **arm64:** podle rozhodnutí T-254 otázka 2 – buď nativní běžec `ubuntu-24.04-arm` / `ubuntu-22.04-arm` (build, testy
  i AOT publish), nebo křížový publish na x64 s kontrolou architektury ELF (AArch64) bez spuštění (obdoba T-236).
- **UI testy bez displeje:** headless Avalonia nepotřebuje X server; testy, které by ho potřebovaly, spouštět pod
  `xvfb-run`, nebo je přeskočit se `SkipReason` (zjistit v T-255).
- **Secret Service a D-Bus testy:** integrační testy T-257 / T-258 v CI pod `dbus-run-session` s `gnome-keyring`, nebo
  skip – otázka 2.
- **Filtr změn (`Changes`)** a povinná kontrola `CI result`: přidat nový job; limity času podle studeného / teplého běhu.
- **Dokumentace:** `docs/prerequisites.md`, oddíl „CI (GitHub Actions)“ – tabulka jobů.

## Akceptační kritéria
- [ ] Job Linux x64 na GitHubu zelený: build Release + Debug, testy (bez E2E prohlížeče, alokační zvlášť), AOT publish
      `linux-x64` s FFmpeg
- [ ] arm64 podle T-254 otázka 2: publish `linux-arm64` + kontrola architektury (a testy, pokud nativní běžec)
- [ ] `CI result` závisí na nových jobech; studený a teplý čas běhu v poznámkách
- [ ] `docs/prerequisites.md` – oddíl CI aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování (lokálně na Linuxu)

## Otevřené otázky
1. **Runner x64:** `ubuntu-22.04` přímo (glibc 2.35 i v CI, runner ale GitHub časem vyřadí), nebo `ubuntu-24.04`
   s kontejnerem `ubuntu:22.04` (stejné prostředí jako build vydání, T-266)?
2. **Integrační testy Secret Service / notifikací v CI:** spouštět pod `dbus-run-session` s `gnome-keyring`, nebo v CI
   přeskočit a ověřovat jen lokálně?

## Poznámky k implementaci
(vyplní agent po dokončení)
