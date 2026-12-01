---
id: T-256
title: Linux – vlastní LGPL build FFmpeg ze zdrojů pro `linux-x64` a `linux-arm64` (načítání `.so`, licence, zdroj u vydání)
status: in-progress
owner: core-dev
priority: P2
platform: linux
depends_on: [T-254, T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254 (`linux-arm64` ve fázi 1, minimální glibc 2.35). Navazuje na T-202
> (Windows), T-225 (Windows ARM64) a T-026 / T-147 (macOS): stejný připnutý tarball, stejná sada funkcí.

## Cíl
První `dotnet build` na Linuxu přeloží knihovny FFmpeg ze stejného připnutého oficiálního tarballu (dnes 9.0.2, LGPL)
a se stejnou sadou kontejnerů, protokolů, parserů a dekodérů jako Windows a macOS; `dotnet publish -r linux-x64`
a `-r linux-arm64` obsahují knihovny `.so` pro danou architekturu a `FFmpeg-LICENSE.txt`; `LayerPeek.Camera.FFmpeg`
knihovny na Linuxu najde a kamera (RTSP, nahrávání, dashcam, timelapse) funguje se simulátorem.

## Rozsah
- **Skript `build/linux/build-ffmpeg.sh`** (obdoba `build/macos/build-ffmpeg.sh` a `build/windows/build-ffmpeg.sh`):
  stejné příznaky `configure` (test `ThirdPartyLicensesTests.FFmpegBuildsOfBothPlatformsHaveTheSameFeatures` rozšířit
  na tři platformy; liší se jen řádky architektury, toolchainu, vláken a HW dekodéru), `--enable-shared --disable-static`,
  `--enable-pic`, kontrola `License: LGPL version 3 or later` v `configure.log`, `BUILD.txt` s řádkem configure
  a toolchainem. HW dekódování VAAPI je druhý krok T-263; tady bez něj (fáze 1 jen software, rozhodnuto 2026-11-29).
- **`build/FFmpeg.targets`:** větev Linux podle RID z `LayerPeekAppRuntimeIdentifier` (T-224): `linux-x64`,
  `linux-arm64`, prázdný RID = architektura hostitele; cache `~/.cache/LayerPeek.Build/ffmpeg/linux-<arch>-<klíč>`
  (nebo `$XDG_CACHE_HOME`); chybějící toolchain (`gcc`/`clang`, `make`, `nasm` pro x64, `pkg-config`, `diffutils`)
  = srozumitelná chyba s návodem a únikem `-p:LayerPeekFFmpegEnabled=false` dřív, než se cokoli stáhne.
- **`linux-arm64` – křížový překlad** (rozhodnuto 2026-11-29, T-254 otázka 2): v kontejneru Ubuntu 22.04 na x64
  s `--enable-cross-compile --arch=aarch64 --target-os=linux --cross-prefix=aarch64-linux-gnu-` (`gcc-aarch64-linux-gnu`)
  a sysroot arm64; arm64 FFmpeg se překládá **jen při požadavku na RID `linux-arm64`** (jako `win-arm64` v T-225),
  běžný build bez RID na x64 ho nepřekládá. Kontrola výsledku: `file` / `readelf -h` = AArch64, `readelf -d` NEEDED jen sourozenecké knihovny FFmpeg a glibc
  (`libc`, `libm`, `libpthread`/`libdl` podle verze), žádné `libva`, `libdrm`, `libX11` bez T-263.
- **Kontejner buildu (rozhodnuto 2026-11-29, T-254 otázka 2; umístění do tohoto úkolu potvrzeno uživatelem):** tento
  úkol založí definici obrazu
  `build/linux/Dockerfile` (Ubuntu 22.04, .NET SDK podle `global.json`, clang, toolchain FFmpeg, `gcc-aarch64-linux-gnu`,
  sysroot arm64 pro FFmpeg i křížový AOT publish `linux-arm64` podle
  https://learn.microsoft.com/dotnet/core/deploying/native-aot/cross-compile) a skript, který v něm spustí build
  z Windows (Docker Desktop s backendem WSL2) i z Linuxu. T-265 použije stejný obraz v CI, T-266 / T-267 ho rozšíří
  o `pwsh`, `vpk` a nfpm. Na vlastním Linuxu vývojáře funguje build x64 i bez kontejneru.
- **glibc 2.35:** knihovny pro vydání se překládají v kontejneru Ubuntu 22.04 (stejně jako AOT binárka, T-266); ověřit
  nejvyšší verzi symbolů `GLIBC_` v `.so`. Cache klíč musí zohlednit prostředí (jinak by se do vydání dostal build
  z novějšího systému vývojáře).
- **Názvy knihoven:** Linux používá `libavformat.so.63`, `libavcodec.so.63`, `libavutil.so.61`, `libswscale.so.10`
  (sonamy, obdoba `libavformat.63.dylib`… na macOS a `avformat-63.dll`… na Windows; bez `swresample`). Vazby
  (`[LibraryImport("swscale-10")]` v `NativeMethods.cs`, `FFmpeg.AutoGen.Bindings.DynamicallyLinked` s `avformat-63`…)
  by na Linuxu hledaly `libswscale-10.so` apod. – rozšířit `FFmpegRuntime.Load` (dnes `SetDllImportResolver` jen na macOS, řádek ~82) o resolver pro
  Linux, který načte knihovny jen ze složky aplikace (stejná bezpečnostní zásada jako T-052 / macOS: žádné systémové
  FFmpeg z `LD_LIBRARY_PATH` ani `/usr/lib`). Mezi sebou se knihovny najdou přes `RUNPATH=$ORIGIN`
  (`--extra-ldflags=-Wl,-rpath,'$$ORIGIN'` nebo `patchelf`, ověřit `readelf -d`). Symlinky `.so` → `.so.N` do publish
  nekopírovat (Velopack / AppImage / balíčky je nemusí zachovat) – stačí soubory s plným jménem, které resolver načte.
- **Testy:** `[FFmpegFact]` (`FFmpegTestEnvironment.CanRun`) běží na Linuxu; testy načtení, dekódování ze vzorku,
  zápisu nahrávky a timelapse. Test resolveru: knihovna mimo složku aplikace se nenačte.
- **Licence a zdroj u vydání (T-199):** `ThirdPartyLicenses.FFmpeg` a okno licencí – řádky configure pro `linux-x64`
  a `linux-arm64`; toolchain (GCC/clang, glibc se nelinkuje staticky – ověřit, zda se přilinkuje něco z `libgcc`)
  a jeho licence. **Jeden** archiv `ffmpeg-source-<verze>-linux.tar.xz` pro obě architektury (rozhodnuto 2026-11-29,
  jako Windows v T-225; tarball, skript, `README.txt` s oběma řádky configure), přípravu ve skriptech vydání dokončí
  T-266.
- **Dokumentace:** `docs/prerequisites.md` (Linux: balíčky pro Ubuntu/Debian, Fedoru, openSUSE, Arch; cache; chyby),
  `docs/architecture.md` (FFmpeg na Linuxu, resolver), komentář v hlavičce `build/FFmpeg.targets`.

## Akceptační kritéria
- [ ] První `dotnet build` na Linuxu x64 přeloží FFmpeg do cache, druhý nic nepřekládá; chybějící toolchain =
      srozumitelná chyba s návodem; arm64 se překládá jen s `-r linux-arm64` (fork: x64 hotové ve forku; `linux-arm64` chybí, viz T-254 otázka 5)
- [ ] `build/linux/Dockerfile` (Ubuntu 22.04, křížový toolchain a sysroot arm64) a skript spuštění z Windows (Docker
      Desktop, WSL2) i z Linuxu; publish `linux-x64` i `linux-arm64` v něm projde (fork: odchylka: fork má `build/linux/Containerfile` (Ubuntu 24.04) a `build/linux/container.sh` pro Podman/Docker na Linuxu, viz T-254 otázka 4)
- [ ] `dotnet publish -r linux-x64` a `-r linux-arm64` obsahují `.so` FFmpeg správné architektury a `FFmpeg-LICENSE.txt`;
      závislosti jen sourozenecké knihovny a glibc (automatická kontrola, Pester nebo xUnit) (fork: x64 hotové, arm64 chybí)
- [ ] `configure.log` potvrdí LGPL 3 nebo novější; test stejné sady funkcí pokrývá Windows, macOS i Linux (fork: fork: konfigurace bez GPL/nonfree ověřená; test sady funkcí pro Linux ověřit)
- [x] `FFmpegRuntime` na Linuxu načte knihovny jen ze složky aplikace (test)
- [x] Kamera se simulátorem na Linuxu: živý obraz, nahrávání, dashcam, timelapse (ručně na x64; arm64 na Raspberry Pi
      → přesunuto do T-270) (fork: x64 ve forku; arm64 → T-270)
- [ ] `ThirdPartyLicenses`, okno licencí a test pokrývají oba buildy Linuxu; jeden archiv zdroje `-linux` pro obě
      architektury připravený (fork: x64 hotové, arm64 chybí)
- [x] `docs/prerequisites.md`, `docs/architecture.md` aktuální
- [x] `dotnet build` a `dotnet test` bez chyb a varování (na Linuxu; Windows a macOS beze změny chování) (fork: Windows a macOS → T-277, T-278)

## Otevřené otázky
1. ~~Způsob sestavení `linux-arm64`~~ → křížový překlad v kontejneru Ubuntu 22.04 se sysroot arm64 (T-254 otázka 2,
   rozhodnuto 2026-11-29).
2. ~~Kdy se arm64 FFmpeg překládá?~~ → jen při požadavku na RID `linux-arm64`, jako `win-arm64` (rozhodnuto 2026-11-29).
3. ~~Jeden archiv zdroje pro obě architektury, nebo jeden na RID?~~ → jeden `ffmpeg-source-<verze>-linux.tar.xz` pro obě
   architektury (rozhodnuto 2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Vlastní LGPL build FFmpeg pro `linux-x64` a kamera na Linuxu jsou hotové ve forku (původní úkol T-262). Chybí `linux-arm64` a kontejner podle plánu. Původní úkoly forku: T-262 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-262 (done)

> Linux – kamera přes FFmpeg (vlastní minimální LGPL build pro `linux-x64`). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-256 otázka 1):** na Linuxu **vždy vlastní minimální LGPL build FFmpeg ze zdrojů**
> (jako T-202 / T-026), nikdy FFmpeg distribuce. Důvod: vazby `FFmpeg.AutoGen` 9.0.1.1 jsou vázané na ABI FFmpeg 9
> (`libavformat` 63, `libavcodec` 63, `libavutil` 61, `libswscale` 10); Ubuntu LTS má starší FFmpeg, Fedora jen
> `ffmpeg-free`.

> **Rozhodnutí uživatele 2026-11-28 (T-256 otázka 2, T-266 otázka 2):** první vydání pro Linux vyjde až po dokončení
> celého rozpadu T-254 až T-270 a T-274 až T-284 – kamera je tedy jeho součástí (žádné MVP bez kamery, žádné předběžné vydání).

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 1):** build FFmpeg pro vydání běží v buildovacím kontejneru Ubuntu
> 24.04 (glibc 2.39, T-255), lokálně i na CI.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-255 otázky 2):** Ubuntu 22.04 se nepodporuje; sdílený buildovací
> kontejner je Ubuntu 24.04 (glibc 2.39). Důvod: standardní podpora 22.04 končí v dubnu 2027 a první vydání pro Linux vyjde
> až po celém rozpadu.

### Cíl
Zapnout kameru (RTSP/H.264, `LayerPeek.Camera.FFmpeg`) na Linuxu. Rozhodnutí uživatele 2026-11-28: **kamera zůstává na
všech OS na FFmpeg** (Media Foundation ani vlastní klient RTSP se nepoužijí).

Stav: `build/FFmpeg.targets` (řádky ~69–166) zná jen platformy `windows` (MSYS2, `build/windows/build-ffmpeg.sh`, T-202)
a `macos` (`build/macos/build-ffmpeg.sh`, T-026); na Linuxu je `_LayerPeekFFmpegPlatform` prázdné, takže
`LayerPeekFFmpegEnabled` je vynuceně `false` a kamera je vypnutá. Testy FFmpeg se bez knihoven přeskakují.
`FFmpegDecoder.cs:1115` už má linuxové errno `EHOSTUNREACH` (113); `ErrorNotSupported` (řádek 66) mapuje Linux na 38
(`ENOSYS`) – ověřit, zda jde o správný kód.

### Rozsah
- **Vlastní minimální build:** `build/linux/build-ffmpeg.sh` po vzoru macOS skriptu (stejný zdrojový archiv a SHA-256
  `LayerPeekFFmpegSourceSha256`, stejné `--disable-*`/`--enable-*` jako T-202: jen RTSP/TCP, H.264, muxer pro nahrávání
  T-144/T-147, žádné externí knihovny, `--enable-shared`, LGPL bez `--enable-gpl`/`--enable-nonfree`), `rpath` `$ORIGIN`
  pro načtení vedle aplikace; nová větev `linux` v `FFmpeg.targets` (RID `linux-x64`, kontrola úplnosti podle
  `libavformat.so.63` atd., cache v `$XDG_CACHE_HOME/LayerPeek.Build/ffmpeg/` místo `$(LOCALAPPDATA)`).
- Build v kontejneru: knihovny pro vydání a CI vznikají v buildovacím kontejneru z T-255 (glibc 2.39), aby běžely na všech
  podporovaných distribucích; běžný `dotnet build` na hostiteli smí skript spustit nativně (pro vývoj) – zapsat, jak se
  liší klíč cache (hostitel vs. kontejner), aby se knihovny z hostitele nedostaly do vydání.
- Načítání systémových knihoven FFmpeg je vyloučené: `FFmpegRuntime` hledá jen knihovny vedle aplikace (test, že se
  nenačte `libavformat` ze systému).
- `FFmpegRuntime` (řádek 82 větev macOS): cesta a pořadí načítání `.so` na Linuxu.
- `ThirdPartyLicenses` / `LICENSE.txt` FFmpeg a zdrojová nabídka LGPL pro linuxové balíčky (obdoba T-202).
- `docs/prerequisites.md` Linux: nativní nástroje pro build (gcc nebo clang, make, nasm, pkg-config) pro Ubuntu/Kubuntu,
  Debian a Arch/CachyOS; doplnit je i do buildovacího kontejneru (T-255).
- Pester testy `build/FFmpeg.Tests.ps1` doplnit o linuxovou větev, pokud ji testují; `build/update-ffmpeg.ps1` musí
  aktualizovat i linuxový skript.
- Zapnuté testy `LayerPeek.Camera.FFmpeg.Tests` na Linuxu proti RTSP simulátoru (`tools/PrusaSimulator`, 127.0.0.1).
- Bezpečnostní omezení T-050 (jen RTSP/TCP a H.264) platí beze změny – test.

### Akceptační kritéria
- [x] První `dotnet build` na Linuxu (bez `-p:LayerPeekFFmpegEnabled=false`) sestaví knihovny FFmpeg ze zdrojů a další
      build je bere z cache; v buildovacím kontejneru totéž
- [x] Knihovny z kontejneru nevyžadují glibc novější než 2.39 (`objdump -T`), zapsáno v poznámkách
- [x] Okno kamery, náhled v Nastavení, snímek, nahrávání, dashcam a timelapse fungují na Linuxu proti simulátoru – okno
      kamery, nahrávání, přehrání nahrávek a timelapse ověřené naživo (Wayland, KDE); dashcam a snímek poplachu testem
      `BedChangeAlarmSimulatorTests` (běží na Linuxu); náhled „Otestovat kameru“ a export JPEG ručně → přesunuto do T-270
- [x] Testy `LayerPeek.Camera.FFmpeg.Tests` na Linuxu běží (nepřeskakují se) a procházejí
- [x] `FFmpeg.targets` na Windows a macOS beze změny chování (CI) – cíle a klíče cache Windows/macOS beze změny, jen
      nové podmínky `linux`; běh na Windows a macOS → přesunuto do T-277 / T-278
- [x] Licence FFmpeg (LGPL) pro Linux uvedená v okně licencí a v balíčku; konfigurace buildu bez GPL/nonfree ověřená
      (`ffmpeg -version` / `avformat_configuration()` v testu) – `FFmpeg-LICENSE.txt` jde do výstupu i publish; balík
      AppImage je T-266
- [x] `docs/prerequisites.md` a `docs/architecture.md` doplněné
- [x] `dotnet build` a `dotnet test` bez chyb a varování

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
- **Build:** `build/linux/build-ffmpeg.sh` po vzoru macOS: stejný tarball (SHA-256 z `FFmpeg.targets`), stejná sada
  `--enable-*/--disable-*` (test `FFmpegBuildsOfAllPlatformsHaveTheSameFeatures` porovnává všechny tři skripty), navíc
  `--enable-pthreads --arch=x86_64 --cc=clang` (clang je v kontejneru i na hostiteli; kontejner nemá gcc). Bez
  hardwarového dekodéru (T-263). Čisté prostředí (`env -i`), kontrola LGPL 3, pthreads a nasm v `configure.log` (bez
  nasm by byl dekodér H.264 několikrát pomalejší – build proto skončí chybou, žádné `--disable-x86asm`).
- **RPATH:** `-Wl,--disable-new-dtags -Wl,-rpath,$ORIGIN` nejde přes `--extra-ldflags` (configure `$` rozbalí); zapisuje se
  řádkem `SHFLAGS += … '-Wl,-rpath,$$$$ORIGIN'` do `ffbuild/config.mak` po configure (SHFLAGS make rozbalí dvakrát,
  uvozovky chrání před shellem). `DT_RPATH` (ne `RUNPATH`) má přednost i před `LD_LIBRARY_PATH`. Skript kontroluje
  architekturu, soname, RPATH a `NEEDED` (jen sourozenci a `libc.so.6`, `libm.so.6`), zapíše nejvyšší potřebnou verzi glibc.
- **Výsledek v kontejneru Ubuntu 24.04** (clang 18.1.3, glibc 2.39): `libavcodec.so.63` 2,1 MB, `libavformat.so.63`
  1,0 MB, `libavutil.so.61` 0,9 MB, `libswscale.so.10` 1,7 MB; `NEEDED` jen `libc.so.6`, `libm.so.6` a sourozenci;
  `objdump -T` → nejvyšší `GLIBC_2.38` (≤ 2.39 ✔). Build asi 30 s na 16 vláknech.
- **`FFmpeg.targets`:** větev `linux` (RID `linux-x64` z hostitele Linux x64 bez RID nebo s `-r linux-x64`), cache
  `$XDG_CACHE_HOME/LayerPeek.Build/ffmpeg/linux-x64-<klíč>/` (prázdná nebo relativní proměnná = `~/.cache`), kontrola
  úplnosti podle `lib/*.so.*`, vlastní cíl `_LayerPeekBuildFFmpegLinux` (kopie macOS cíle: stejné staging / přejmenování /
  úklid; kontrola nástrojů `clang make nasm tar xz cmp readelf` před stažením s chybou a příkazy pro Ubuntu/Debian a Arch).
  Cíle Windows a macOS beze změny (jen nové podmínky `linux` vedle nich; klíč cache Windows/macOS nezměněn).
- **Hostitel vs. kontejner:** klíč cache obsahuje i `/etc/os-release`, takže knihovny hostitele (CachyOS, glibc 2.44)
  a kontejneru nikdy nesdílejí složku; kontejner má navíc vlastní svazek s `~/.cache`. Vydání a CI berou knihovny jen
  z kontejneru (T-255, T-265); test `TheBuildRecordsItsGlibcRequirementAndTheContainerKeepsIt` hlídá ≤ 2.39 u buildu
  z Ubuntu 24.04.
- **`FFmpegRuntime`:** resolver i na Linuxu (`LinuxFileName`: `avformat-63` → `libavformat.so.63`), načítá jen ze složky
  aplikace; test `OnlyTheLibrariesOfTheApplicationFolderAreLoaded` čte `/proc/self/maps` (žádná `libav*`/`libsw*`
  odjinud). `ErrorNotSupported` = `AVERROR(38)` je na Linuxu správně (`ENOSYS` = 38; macOS 78, Windows 40).
- **Licence:** `ThirdPartyLicenses.FFmpegBuildPlatform` (Windows / MacOS / Linux) místo `bool macOS`: okno licencí má
  linuxovou poznámku `LicensesFFmpegNoteLinux` (8 jazyků, nahraditelné `.so` vedle aplikace) a odkaz na
  `build/linux/build-ffmpeg.sh` u tagu vydání; O aplikaci odkazuje na `ffmpeg-source-<verze>-linux.tar.xz`.
  `FFmpeg-LICENSE.txt` (COPYING.LGPLv3) jde s knihovnami do výstupu i publish. Archiv zdrojů k vydání vyrobí nástroje
  vydání (`scripts/ReleaseTools`, `ValidateSet('windows','macos')`) až v T-266 / T-265 – poznámka tam.
- **`build/update-ffmpeg.ps1`:** připomínka po aktualizaci jmenuje i linuxový skript a názvy knihoven; porovnání seznamů
  knihoven zůstává Windows ↔ macOS (linuxový seznam hlídají testy). Pester testy beze změny (`linux-x64` na hostiteli
  Windows dál nic nedělá).
- **Buildovací kontejner:** nástroje (`clang`, `make`, `nasm`, `diffutils`, `xz-utils`, binutils) už měl z T-255.
- **Testy:** `FFmpegLinuxBuildTests` (4 knihovny bez hardwarových dekodérů, konfigurace LGPL bez externích knihoven a jen
  dekodér h264, načtení jen ze složky aplikace, glibc), `FFmpegTestEnvironment` zná Linux (knihovny vedle testů → testy
  musí běžet, ne se přeskočit), `LinuxLibraryNamesAreTheSonamesOfAnFFmpegBuild`, licence a O aplikaci s Linuxem,
  `FFmpegLinuxBuildIsLgplOnlyWithoutHardwareDecoders`. V kontejneru `LayerPeek.Camera.FFmpeg.Tests` 203 prošlo,
  30 přeskočeno (hardwarové dekódování, Windows/macOS build, lokální klip).
- **Ověřeno naživo (CachyOS, KDE Plasma 6.8.3, Wayland, simulátor):** okno kamery s obrazem 1280 × 720 (software),
  ruční nahrávání 28 s (699 snímků H.264, `ffprobe`), timelapse (časový spouštěč po 30 s: 2 snímky za minutu),
  přehrání nahrávek v aplikaci (uživatel). Build na hostiteli: clang 23.1.5, glibc 2.44 (`Needs glibc: 2.44`, jen vývoj),
  první build ~40 s včetně FFmpeg; `nasm` bylo potřeba doinstalovat (`docs/prerequisites.md`).
- **Testy celkem:** hostitel i kontejner 11 835, 0 selhání (přeskočeno 930 místo 1 058 – testy FFmpeg teď běží).
- **Přesunuto:** náhled „Otestovat kameru“ a export timelapse do JPEG na matici → T-270; běh `FFmpeg.targets` na
  Windows a macOS → T-277 / T-278.
