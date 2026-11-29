---
id: T-256
title: Linux – vlastní LGPL build FFmpeg ze zdrojů pro `linux-x64` a `linux-arm64` (načítání `.so`, licence, zdroj u vydání)
status: todo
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
  a toolchainem. HW dekódování VAAPI je T-263 (tady bez něj, pokud uživatel nerozhodne jinak).
- **`build/FFmpeg.targets`:** větev Linux podle RID z `LayerPeekAppRuntimeIdentifier` (T-224): `linux-x64`,
  `linux-arm64`, prázdný RID = architektura hostitele; cache `~/.cache/LayerPeek.Build/ffmpeg/linux-<arch>-<klíč>`
  (nebo `$XDG_CACHE_HOME`); chybějící toolchain (`gcc`/`clang`, `make`, `nasm` pro x64, `pkg-config`, `diffutils`)
  = srozumitelná chyba s návodem a únikem `-p:LayerPeekFFmpegEnabled=false` dřív, než se cokoli stáhne.
- **`linux-arm64`:** podle rozhodnutí T-254 otázka 2 (křížový překlad se sysroot, nativně na arm64, nebo emulace).
  Kontrola výsledku: `file` / `readelf -h` = AArch64, `readelf -d` NEEDED jen sourozenecké knihovny FFmpeg a glibc
  (`libc`, `libm`, `libpthread`/`libdl` podle verze), žádné `libva`, `libdrm`, `libX11` bez T-263.
- **glibc 2.35:** knihovny pro vydání se překládají v prostředí Ubuntu 22.04 (stejně jako AOT binárka, T-266); ověřit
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
  a jeho licence. Archiv `ffmpeg-source-<verze>-linux.tar.xz` (tarball, skript, `README.txt` s oběma řádky configure),
  přípravu ve skriptech vydání dokončí T-266.
- **Dokumentace:** `docs/prerequisites.md` (Linux: balíčky pro Ubuntu/Debian, Fedoru, openSUSE, Arch; cache; chyby),
  `docs/architecture.md` (FFmpeg na Linuxu, resolver), komentář v hlavičce `build/FFmpeg.targets`.

## Akceptační kritéria
- [ ] První `dotnet build` na Linuxu x64 přeloží FFmpeg do cache, druhý nic nepřekládá; chybějící toolchain =
      srozumitelná chyba s návodem
- [ ] `dotnet publish -r linux-x64` a `-r linux-arm64` obsahují `.so` FFmpeg správné architektury a `FFmpeg-LICENSE.txt`;
      závislosti jen sourozenecké knihovny a glibc (automatická kontrola, Pester nebo xUnit)
- [ ] `configure.log` potvrdí LGPL 3 nebo novější; test stejné sady funkcí pokrývá Windows, macOS i Linux
- [ ] `FFmpegRuntime` na Linuxu načte knihovny jen ze složky aplikace (test)
- [ ] Kamera se simulátorem na Linuxu: živý obraz, nahrávání, dashcam, timelapse (ručně na x64; arm64 na Raspberry Pi
      → přesunuto do T-270)
- [ ] `ThirdPartyLicenses`, okno licencí a test pokrývají oba buildy Linuxu; archiv zdroje `-linux` připravený
- [ ] `docs/prerequisites.md`, `docs/architecture.md` aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování (na Linuxu; Windows a macOS beze změny chování)

## Otevřené otázky
1. **Způsob sestavení `linux-arm64`** – rozhoduje T-254 otázka 2 (tento úkol se do rozhodnutí neimplementuje pro arm64;
   x64 může začít dřív).
2. **Kdy se arm64 FFmpeg překládá?** Jen při požadavku na RID `linux-arm64` (jako `win-arm64` v T-225), nebo vždy?
3. **Jeden archiv zdroje `ffmpeg-source-<verze>-linux.tar.xz` pro obě architektury** (jako Windows v T-225), nebo jeden
   na RID?

## Poznámky k implementaci
(vyplní agent po dokončení)
