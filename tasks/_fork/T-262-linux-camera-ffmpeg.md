---
id: T-256
title: Linux – kamera přes FFmpeg (vlastní minimální LGPL build pro `linux-x64`)
status: done
owner: core-dev
priority: P2
platform: linux
depends_on: [T-255]
---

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

## Cíl
Zapnout kameru (RTSP/H.264, `LayerPeek.Camera.FFmpeg`) na Linuxu. Rozhodnutí uživatele 2026-11-28: **kamera zůstává na
všech OS na FFmpeg** (Media Foundation ani vlastní klient RTSP se nepoužijí).

Stav: `build/FFmpeg.targets` (řádky ~69–166) zná jen platformy `windows` (MSYS2, `build/windows/build-ffmpeg.sh`, T-202)
a `macos` (`build/macos/build-ffmpeg.sh`, T-026); na Linuxu je `_LayerPeekFFmpegPlatform` prázdné, takže
`LayerPeekFFmpegEnabled` je vynuceně `false` a kamera je vypnutá. Testy FFmpeg se bez knihoven přeskakují.
`FFmpegDecoder.cs:1115` už má linuxové errno `EHOSTUNREACH` (113); `ErrorNotSupported` (řádek 66) mapuje Linux na 38
(`ENOSYS`) – ověřit, zda jde o správný kód.

## Rozsah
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

## Akceptační kritéria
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

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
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
