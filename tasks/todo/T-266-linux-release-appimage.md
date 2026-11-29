---
id: T-266
title: Linux – vydání: build v prostředí glibc 2.35, AppImage přes Velopack a skripty vydání (`linux-x64`, `linux-arm64`)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-256, T-257, T-258, T-259, T-260, T-261, T-264]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254 – minimální glibc 2.35 (build v kontejneru / prostředí Ubuntu 22.04),
> AppImage přes Velopack s aktualizacemi, `linux-arm64` ve fázi 1. Navazuje na T-055 (skripty vydání), T-113 (oddělené
> vydání OS), T-181 / T-197 (podpis feedu), T-199 (zdroj FFmpeg u vydání), T-200 (neměnná vydání).

## Cíl
`scripts/release-build.ps1` (pwsh na Linuxu) sestaví na Linuxu pro `linux-x64` a `linux-arm64` Native AOT aplikaci
s FFmpeg v prostředí s glibc 2.35, zabalí ji Velopackem do AppImage, podepíše feed `releases.linux-<arch>.json`
a připraví `SHA256SUMS-linux.txt` a `ffmpeg-source-<verze>-linux.tar.xz`; `release-upload.ps1` je přidá do stejného
GitHub vydání jako Windows a macOS (soubor kontrolních součtů poslední, T-113). Balíčky deb/rpm/AUR (T-267) a Flathub
(T-268) na výstupu tohoto úkolu stavějí.

## Rozsah
- **Prostředí buildu (glibc 2.35):** kontejner `ubuntu:22.04` (Docker / Podman – otázka 1) nebo VM Ubuntu 22.04 s .NET
  SDK, clang, toolchainem FFmpeg a `vpk`; skript nebo `Containerfile` v `build/linux/`. Kontrola po buildu: nejvyšší
  `GLIBC_` symbol binárky a všech `.so` ≤ 2.35 (automatická kontrola, selže vydání).
- **`linux-arm64`:** podle T-254 otázka 2 (křížově se sysroot Ubuntu 22.04 arm64, nativně, nebo emulace).
- **AppImage:** `vpk pack` pro Linux (`--icon` PNG, `--categories`, `.desktop` s ID aplikace z T-259 otázka 3,
  `StartupWMClass`); název souboru (např. `LayerPeek-<verze>-linux-x64.AppImage`); AppStream metadata uvnitř
  (sdílí T-268). Spuštění AppImage vyžaduje na hostiteli FUSE 2 (`libfuse2` / `libfuse2t64`; Ubuntu 24.04 ho nemá
  ve výchozí instalaci) – ověřit, zda Velopack AppImage používá runtime s FUSE 2, 3 nebo statický, a zapsat do příručky
  (T-269).
- **Podepsaný feed (T-181, T-197):** `releases.linux-x64.json(.sig)` a `releases.linux-arm64.json(.sig)`; `-SignOnly`
  funguje i pro Linux.
- **Kontrolní součty a nahrání:** `SHA256SUMS-linux.txt` (podle T-264 otázka 2), `Get-ChecksumFileName` v
  `scripts/ReleaseTools`, `release-upload.ps1` a `release.ps1` s OS Linux; neměnná vydání (T-200) – soubory Linuxu
  přidat do konceptu, než ho uživatel zveřejní.
- **Zdroj FFmpeg:** `ffmpeg-source-<verze>-linux.tar.xz` z T-256 (T-199).
- **Archiv bez AppImage** (`.tar.gz` s binárkou, jako macOS) – otázka 2.
- **AOT smoke (`scripts/aot-smoke.ps1`):** varianta pro Linux (spuštění publikované binárky s izolovaným profilem
  `XDG_CONFIG_HOME` / `XDG_DATA_HOME` / `XDG_CACHE_HOME`, kontrola logu, úklid).
- **Pester testy** skriptů (`tests/LayerPeek.Scripts.Tests`, `ReleaseTools.Tests.ps1`) pro Linux.
- **Dokumentace:** `docs/release.md` (postup vydání na Linuxu, pořadí vůči Windows / macOS), `docs/prerequisites.md`
  (prostředí buildu, `vpk`).

## Akceptační kritéria
- [ ] `release-build.ps1` na Linuxu vytvoří AppImage `linux-x64` a `linux-arm64`, podepsané feedy, `SHA256SUMS-linux.txt`
      a archiv zdroje FFmpeg; automatická kontrola glibc ≤ 2.35 a architektury ELF
- [ ] AppImage se spustí na Ubuntu 22.04 i na nejnovější referenční distribuci (Debian 13, Fedora) – ručně → T-270
- [ ] Aktualizace AppImage ze zkušebního vydání na další verzi projde (zkušební vydání → T-270)
- [ ] `release-upload.ps1` / `release.ps1` přidají soubory Linuxu do vydání, soubor kontrolních součtů poslední
- [ ] `aot-smoke.ps1` na Linuxu projde a po sobě nic nenechá
- [ ] Pester testy skriptů pro Linux; `docs/release.md` a `docs/prerequisites.md` aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Prostředí buildu vydání:** Docker, Podman, nebo VM / WSL2 s Ubuntu 22.04? (Docker Desktop má licenční podmínky pro
   firmy; Podman je Apache-2.0.)
2. **Kromě AppImage i `.tar.gz`** s binárkou (pro ruční instalaci a jako zdroj pro AUR `-bin`), nebo jen AppImage?
3. **Pořadí vydání:** nahrávat Linux od prvního vydání po dokončení série, nebo nejdřív jako předběžné vydání (pre-release)
   jen pro Linux?

## Poznámky k implementaci
(vyplní agent po dokončení)
