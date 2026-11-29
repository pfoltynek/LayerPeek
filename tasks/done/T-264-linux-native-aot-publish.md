---
id: T-264
title: Linux – Native AOT publish `linux-x64` v kontejneru Ubuntu 24.04 (glibc 2.39, AOT smoke test)
status: done
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-253, T-262]
---

> **Rozhodnutí uživatele 2026-11-28 (T-264 otázka 1):** buildy pro Linux běží **v kontejneru od začátku** – lokální
> buildy vydání a, kde to jde, i CI – v kontejneru Ubuntu 24.04 (glibc 2.39), pro Native AOT i build FFmpeg. Podman nebo
> Docker se stává prerekvizitou Linuxu (`docs/prerequisites.md`). Důvod: glibc je kompatibilní jen dopředu; AOT i FFmpeg
> se linkují proti glibc buildovacího hostitele.

> **Rozhodnutí uživatele 2026-11-28 (T-264 otázka 2):** minimální glibc 2.39 (Ubuntu 24.04).

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-253 otázky 2 a T-264 otázek 1–2):** **Ubuntu 22.04 se nepodporuje.** Podporované Ubuntu =
> LTS 24.04 a 26.04 + nejnovější ne-LTS (varianty GNOME i KDE/Kubuntu); minimální glibc **2.39** (Ubuntu 24.04); sdílený
> buildovací kontejner je **Ubuntu 24.04**. Důvod: standardní podpora 22.04 končí v dubnu 2027 a první vydání pro Linux
> vyjde až po dokončení celého rozpadu.
> (V prvním kole 2026-11-28 to byl kontejner Ubuntu 22.04 a glibc 2.35.)

## Cíl
`dotnet publish src/LayerPeek.App -c Release -r linux-x64` vytvoří funkční binárku Native AOT bez varování trimu/AOT,
sestavenou v buildovacím kontejneru Ubuntu 24.04 (T-253) a spustitelnou na všech podporovaných distribucích (matice
v T-270). Dnes jsou publikované RID jen `win-x64`, `win-arm64` a `osx-arm64`.

## Rozsah
- `docs/prerequisites.md` Linux: Podman nebo Docker (build vydání v kontejneru) a pro nativní publish mimo kontejner
  nástroje pro Native AOT podle dokumentace .NET
  (https://learn.microsoft.com/dotnet/core/deploying/native-aot/#prerequisites: `clang`, `zlib` dev, na Ubuntu
  `sudo apt install clang zlib1g-dev` (Ubuntu i Debian), na Arch/CachyOS `clang zlib`), příkaz publish.
- Publish v buildovacím kontejneru (s FFmpeg z T-262) a běh
  publikované binárky: start, tray, Nastavení, Diagnostika, simulátor; `scripts/aot-smoke.ps1` na Linuxu (pwsh 7).
- **Základ glibc:** ověřit, že publikovaná binárka a všechny přibalené `.so` nevyžadují glibc novější než 2.39
  (`objdump -T | grep GLIBC_`); kontrola jako krok skriptu vydání (selže při novější verzi).
- Nativní závislosti publikované aplikace (`ldd`): Skia, HarfBuzz (z Avalonie), FFmpeg `.so`, `libwayland-client` (backend
  Wayland, T-256), `libX11`/`libICE`/`libSM` (volba X11), fontconfig – zapsat do poznámek jako podklad pro balení (T-265) a příručku (T-269).
- `ThirdPartyLicenses`: licence nativních knihoven přibalených v linuxovém publish (Skia, HarfBuzz – už jsou pro
  Windows/macOS?) ověřit pro Linux.
- `scripts/release-build.ps1`: RID `linux-x64` jako výchozí RID na Linuxu (vzor macOS: „výchozí RID tohoto OS“); publish
  spouští v buildovacím kontejneru (Podman, náhradně Docker); jen build, balení a nahrání řeší T-265.

## Akceptační kritéria
- [x] Publish `linux-x64` v buildovacím kontejneru Ubuntu 24.04 bez chyb a bez varování trimu/AOT
- [x] Binárka ani přibalené knihovny nevyžadují glibc > 2.39 (kontrola ve skriptu)
- [x] Publikovaná binárka nastartuje na Ubuntu 24.04 i na Arch/CachyOS, smoke test projde (ostatní kombinace matice →
      T-270) – CachyOS ověřen; Ubuntu 24.04 → přesunuto do T-270 (rozhodnutí uživatele 2026-11-29, VM z T-272)
- [x] Seznam nativních závislostí zapsaný v poznámkách a `docs/prerequisites.md`; Podman/Docker v prerekvizitách
- [x] `scripts/release-build.ps1` na Linuxu sestaví `linux-x64` (Pester testy skriptu doplněné, na Windows/macOS beze
      změny)
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)
- Rozhodnutí uživatele 2026-11-29: PowerShell 7 na vývojovém stroji jako dotnet global tool; start binárky na Ubuntu 24.04
  se ověří v T-270 / ve VM z T-272, ne v T-264.

## Poznámky k implementaci
Hotovo 2026-11-29 na M5 (CachyOS, KDE Plasma 6 Wayland), kontejner Ubuntu 24.04 (Podman).

**Skripty vydání (ReleaseTools.psm1, release-build.ps1, aot-smoke.ps1)**
- Tabulka RID: `linux-x64` (`Os = linux`, výchozí na Linuxu, `Uploadable = $false` s důvodem „T-265“). `Get-HostOs` vrací
  `linux`, `Get-HostRuntime` a `Test-RuntimeRunnable` znají předponu `linux`.
- `release-build.ps1` na Linuxu: build (Release, `-warnaserror`), testy a `dotnet publish -r linux-x64 -warnaserror` přes
  `build/linux/container.sh` (`Get-LinuxContainerBuildCommands`, publish do `artifacts/release/<verze>/publish/linux-x64`,
  vrácený přes `--export`), pak `Get-GlibcRequirementProblems` (objdump `-T` spustitelného souboru a všech `.so`; jen
  odkazy `*UND*` na `GLIBC_x.y`; novější než 2.39 = build selže) a smoke test na hostiteli. Kontrola nástrojů: Podman
  nebo Docker. Bez balení a podpisu: bez `-SkipFeedSignature` skript na Linuxu odmítne (feed až T-265); bez souborů
  v `dist/` se nepíše ani `SHA256SUMS-linux.txt`.
- `release.ps1` a `release-upload.ps1` na Linuxu odmítnou běžet (`Assert-ReleaseHostOs`, odkaz na T-265).
- `aot-smoke.ps1`: výchozí RID `linux-x64`; na Linuxu odsune a vrátí XDG složky aplikace (`$XDG_DATA_HOME`,
  `$XDG_STATE_HOME` s logy, `$XDG_CONFIG_HOME`, `$XDG_CACHE_HOME` + `/LayerPeek`, nikdy `LayerPeek.Build`).
- `build/linux/container.sh`: příkazy běží s `--init`. Bez něj `dotnet test` v kontejneru spadl („Error while reaping
  child“, .NET jako PID 1 sklízí cizí podřízené procesy).

**Ověření**
- `pwsh scripts/release-build.ps1 -SkipFeedSignature`: build v kontejneru bez varování, `dotnet test` v kontejneru
  11 623 testů, 0 selhalo; AOT publish bez varování trimu / AOT; glibc: 7 souborů, nejnovější potřebná 2.38 (≤ 2.39);
  smoke test na hostiteli PASSED; profil uživatele beze změny (XDG složky LayerPeek neexistovaly před ani po).
- Ruční běh publikované binárky (izolované `XDG_*_HOME`, bez `DOTNET_ROOT`) proti simulátoru: menu v panelu, okno
  kamery (software, obraz), Nastavení, Diagnostika; v logu žádné `WRN` / `ERR`.
- Velikosti: `LayerPeek` 43,9 MB, `libSkiaSharp.so` 11,2 MB, `libHarfBuzzSharp.so` 2,8 MB, FFmpeg 5,8 MB; navíc
  `LayerPeek.dbg` 87 MB a `*.pdb` (co jde do AppImage → T-265).

**Nativní závislosti** (podklad pro T-265 a T-269; tabulka i v `docs/prerequisites.md`, oddíl Linux): `NEEDED`
spustitelného souboru jen `libc.so.6`, `libm.so.6`, `ld-linux-x86-64.so.2`. Přibalené `libSkiaSharp.so` (ze systému
`libfontconfig.so.1`), `libHarfBuzzSharp.so`, FFmpeg (jen glibc). Za běhu přes `dlopen` (`/proc/<pid>/maps`):
`libwayland-client`, `libwayland-cursor`, `libwayland-egl`, `libxkbcommon`, `libEGL` + Mesa (Wayland), `libX11`,
`libX11-xcb`, `libxcb*` (X11 / EGL), `libicuuc` / `libicui18n` / `libicudata` (globalizace), `libssl.so.3`,
`libcrypto.so.3`, `libz.so.1`, `libfontconfig` (FreeType, Expat). `libdbus` ne (Tmds.DBus je spravovaný).

**Licence:** `ThirdPartyLicenses` už uvádí `SkiaSharp.NativeAssets.Linux` a `HarfBuzzSharp.NativeAssets.Linux`; společné
nativní licence (`skia-harfbuzz-native-notices.txt`) obsahují i FreeType, Expat, libpng a další knihovny linuxové
`libSkiaSharp.so`. Beze změny.

**Testy skriptů:** s nainstalovaným pwsh se na Linuxu poprvé spustily Pester testy (předtím přeskočené). Nové testy:
runtime `linux-x64`, `Assert-ReleaseHostOs`, příkazy kontejneru, `Get-LinuxContainerEngine` / kontrola nástrojů, glibc
(`Get-GlibcSymbolVersions`, `Get-GlibcRequirementProblems` s náhradním objdump), složky smoke testu na Linuxu. Úpravy
kvůli Linuxu: náhradní spustitelný soubor testu bundlu macOS má bit spuštění; bloky orchestrátoru, které spouštějí
vydání z „tohoto OS“, se na Linuxu přeskočí (Linux nic nevydává do T-265); test skutečného `CHANGELOG.md` se přeskočí
i podle datované sekce verze (klon bez tagů, např. fork). Výsledky na Linuxu: ReleaseTools 344 / 0 selhalo,
ReleaseOrchestrator 78 / 0, VerifyTools 110 / 0, windows-verify 3 / 0.

**Prostředí (uživatel, ne repozitář):** PowerShell 7.6.10 jako dotnet tool (7.7.0 na Linuxu padá na ETW knihovně
Windows), runtime .NET 10 do `~/.dotnet`, Pester 6.2.0. Zapsáno v `docs/prerequisites.md`.

**Mimo rozsah, zapsáno do T-265:** okna na Waylandu nemají ikonu (Avalonia `Window.Icon` na Waylandu ignoruje, ikonu
bere kompozitor z `.desktop` podle app-id); T-265 doplněn o `LayerPeek.MiniPreview.desktop`.

**Přesunuto do T-270:** start publikované binárky na Ubuntu 24.04 (M1) a M2–M4.
