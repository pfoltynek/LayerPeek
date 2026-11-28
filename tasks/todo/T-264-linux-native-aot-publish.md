---
id: T-264
title: Linux – Native AOT publish `linux-x64` v kontejneru Ubuntu 22.04 (glibc 2.35, AOT smoke test)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-253, T-262]
---

> **Rozhodnutí uživatele 2026-11-28 (T-264 otázka 1):** buildy pro Linux běží **v kontejneru od začátku** – lokální
> buildy vydání a, kde to jde, i CI – v kontejneru Ubuntu 22.04 (glibc 2.35), pro Native AOT i build FFmpeg. Podman nebo
> Docker se stává prerekvizitou Linuxu (`docs/prerequisites.md`). Důvod: glibc je kompatibilní jen dopředu; AOT i FFmpeg
> se linkují proti glibc buildovacího hostitele.

> **Rozhodnutí uživatele 2026-11-28 (T-264 otázka 2):** minimální glibc 2.35 (Ubuntu 22.04).

## Cíl
`dotnet publish src/LayerPeek.App -c Release -r linux-x64` vytvoří funkční binárku Native AOT bez varování trimu/AOT,
sestavenou v buildovacím kontejneru Ubuntu 22.04 (T-253) a spustitelnou na všech podporovaných distribucích (matice
v T-270). Dnes jsou publikované RID jen `win-x64`, `win-arm64` a `osx-arm64`.

## Rozsah
- `docs/prerequisites.md` Linux: Podman nebo Docker (build vydání v kontejneru) a pro nativní publish mimo kontejner
  nástroje pro Native AOT podle dokumentace .NET
  (https://learn.microsoft.com/dotnet/core/deploying/native-aot/#prerequisites: `clang`, `zlib` dev, na Ubuntu
  `sudo apt install clang zlib1g-dev` (Ubuntu i Debian), na Arch/CachyOS `clang zlib`), příkaz publish.
- Publish v buildovacím kontejneru (s FFmpeg z T-262) a běh
  publikované binárky: start, tray, Nastavení, Diagnostika, simulátor; `scripts/aot-smoke.ps1` na Linuxu (pwsh 7).
- **Základ glibc:** ověřit, že publikovaná binárka a všechny přibalené `.so` nevyžadují glibc novější než 2.35
  (`objdump -T | grep GLIBC_`); kontrola jako krok skriptu vydání (selže při novější verzi).
- Nativní závislosti publikované aplikace (`ldd`): Skia, HarfBuzz (z Avalonie), FFmpeg `.so`, `libwayland-client` (backend
  Wayland, T-256), `libX11`/`libICE`/`libSM` (volba X11), fontconfig – zapsat do poznámek jako podklad pro balení (T-265) a příručku (T-269).
- `ThirdPartyLicenses`: licence nativních knihoven přibalených v linuxovém publish (Skia, HarfBuzz – už jsou pro
  Windows/macOS?) ověřit pro Linux.
- `scripts/release-build.ps1`: RID `linux-x64` jako výchozí RID na Linuxu (vzor macOS: „výchozí RID tohoto OS“); publish
  spouští v buildovacím kontejneru (Podman, náhradně Docker); jen build, balení a nahrání řeší T-265.

## Akceptační kritéria
- [ ] Publish `linux-x64` v buildovacím kontejneru Ubuntu 22.04 bez chyb a bez varování trimu/AOT
- [ ] Binárka ani přibalené knihovny nevyžadují glibc > 2.35 (kontrola ve skriptu)
- [ ] Publikovaná binárka nastartuje na Ubuntu 22.04 i na Arch/CachyOS, smoke test projde (ostatní kombinace matice →
      T-270)
- [ ] Seznam nativních závislostí zapsaný v poznámkách a `docs/prerequisites.md`; Podman/Docker v prerekvizitách
- [ ] `scripts/release-build.ps1` na Linuxu sestaví `linux-x64` (Pester testy skriptu doplněné, na Windows/macOS beze
      změny)
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
