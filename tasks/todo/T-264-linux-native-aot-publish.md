---
id: T-264
title: Linux – Native AOT publish `linux-x64` (prerekvizity, glibc, AOT smoke test)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-253]
---

## Cíl
`dotnet publish src/LayerPeek.App -c Release -r linux-x64` vytvoří funkční binárku Native AOT bez varování trimu/AOT,
spustitelnou na podporovaných distribucích (T-253 otázka 2). Dnes jsou publikované RID jen `win-x64`, `win-arm64` a
`osx-arm64`.

## Rozsah
- `docs/prerequisites.md` Linux: nástroje pro Native AOT podle dokumentace .NET
  (https://learn.microsoft.com/dotnet/core/deploying/native-aot/#prerequisites: `clang`, `zlib` dev, na Ubuntu
  `sudo apt install clang zlib1g-dev`, na Fedoře `clang zlib-devel`, na Arch `clang zlib`), příkaz publish.
- Ověřit publish (s FFmpeg, pokud je T-262 hotový; jinak `-p:LayerPeekFFmpegEnabled=false` a zapsat) a běh
  publikované binárky: start, tray, Nastavení, Diagnostika, simulátor; `scripts/aot-smoke.ps1` na Linuxu (pwsh 7).
- **Základ glibc:** AOT binárka se linkuje proti glibc hostitele; build na Arch/CachyOS (nejnovější glibc) nepoběží na
  starší distribuci. Zjistit minimální verzi (`objdump -T | grep GLIBC_`) a podle otázky 1 zvolit, kde se vydání sestavuje.
- Nativní závislosti publikované aplikace (`ldd`): Skia, HarfBuzz (z Avalonie), FFmpeg `.so`, `libX11`/`libICE`/`libSM`,
  fontconfig – zapsat do poznámek jako podklad pro balení (T-265) a příručku (T-269).
- `ThirdPartyLicenses`: licence nativních knihoven přibalených v linuxovém publish (Skia, HarfBuzz – už jsou pro
  Windows/macOS?) ověřit pro Linux.
- `scripts/release-build.ps1`: RID `linux-x64` jako výchozí RID na Linuxu (vzor macOS: „výchozí RID tohoto OS“) – jen build
  a archiv; balení a nahrání řeší T-265.

## Akceptační kritéria
- [ ] Publish `linux-x64` na Linuxu bez chyb a bez varování trimu/AOT
- [ ] Publikovaná binárka nastartuje na vývojářském stroji i na referenční distribuci (T-253 otázka 2), smoke test projde
- [ ] Minimální glibc a seznam nativních závislostí zapsané v poznámkách a `docs/prerequisites.md`
- [ ] `scripts/release-build.ps1` na Linuxu sestaví `linux-x64` (Pester testy skriptu doplněné, na Windows/macOS beze
      změny)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Kde se sestavuje vydání pro Linux** (blokuje kritérium o referenční distribuci a vydání). (a) Na vývojářském stroji
   (CachyOS) – nejjednodušší, ale nejnovější glibc vyloučí Ubuntu/Debian LTS; (b) v kontejneru se starší glibc (např.
   oficiální obraz .NET pro cross-build nebo Ubuntu 22.04, Podman/Docker na stroji vývojáře); (c) na CI runneru
   `ubuntu-22.04` / `ubuntu-24.04` (T-267, vydání dnes vznikají lokálně skripty T-055). **Doporučení:** (b) – zachová
   lokální vydání jako na Windows/macOS a podporu LTS distribucí; nástroj kontejneru je nová vývojářská prerekvizita.
2. **Minimální podporovaná glibc / distribuce** – např. glibc 2.35 (Ubuntu 22.04) nebo 2.39 (Ubuntu 24.04). Souvisí
   s T-253 otázkou 2. **Doporučení:** glibc 2.35.

## Poznámky k implementaci
(vyplní agent po dokončení)
