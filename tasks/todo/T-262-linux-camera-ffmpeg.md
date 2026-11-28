---
id: T-262
title: Linux – kamera přes FFmpeg (knihovny LGPL pro `linux-x64`)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-253]
---

## Cíl
Zapnout kameru (RTSP/H.264, `LayerPeek.Camera.FFmpeg`) na Linuxu. Rozhodnutí uživatele 2026-11-28: **kamera zůstává na
všech OS na FFmpeg** (Media Foundation ani vlastní klient RTSP se nepoužijí).

Stav: `build/FFmpeg.targets` (řádky ~69–166) zná jen platformy `windows` (MSYS2, `build/windows/build-ffmpeg.sh`, T-202)
a `macos` (`build/macos/build-ffmpeg.sh`, T-026); na Linuxu je `_LayerPeekFFmpegPlatform` prázdné, takže
`LayerPeekFFmpegEnabled` je vynuceně `false` a kamera je vypnutá. Testy FFmpeg se bez knihoven přeskakují.
`FFmpegDecoder.cs:1115` už má linuxové errno `EHOSTUNREACH` (113); `ErrorNotSupported` (řádek 66) mapuje Linux na 38
(`ENOSYS`) – ověřit, zda jde o správný kód.

## Rozsah
- Podle otázky 1:
  - (a) **vlastní minimální build:** `build/linux/build-ffmpeg.sh` po vzoru macOS skriptu (stejný zdrojový archiv a
    SHA-256 `LayerPeekFFmpegSourceSha256`, stejné `--disable-*`/`--enable-*` jako T-202: jen RTSP/TCP, H.264, muxer pro
    nahrávání T-144/T-147, žádné externí knihovny, `--enable-shared`, LGPL bez `--enable-gpl`/`--enable-nonfree`), `rpath`
    `$ORIGIN` pro načtení vedle aplikace; nová větev `linux` v `FFmpeg.targets` (RID `linux-x64`, kontrola úplnosti podle
    `libavformat.so.63` atd., cache v `$XDG_CACHE_HOME/LayerPeek.Build/ffmpeg/` místo `$(LOCALAPPDATA)`);
  - (b) **systémové knihovny** distribuce: načítání `libavformat.so.<major>` ze systému, kontrola verze major při startu
    a srozumitelná chyba, když chybí / jiná major verze.
- `FFmpegRuntime` (řádek 82 větev macOS): cesta a pořadí načítání `.so` na Linuxu.
- `ThirdPartyLicenses` / `LICENSE.txt` FFmpeg a zdrojová nabídka LGPL pro linuxové balíčky (obdoba T-202).
- `docs/prerequisites.md` Linux: nativní nástroje pro build (gcc nebo clang, make, nasm, pkg-config) podle distribuce.
- Pester testy `build/FFmpeg.Tests.ps1` doplnit o linuxovou větev, pokud ji testují; `build/update-ffmpeg.ps1` musí
  aktualizovat i linuxový skript.
- Zapnuté testy `LayerPeek.Camera.FFmpeg.Tests` na Linuxu proti RTSP simulátoru (`tools/PrusaSimulator`, 127.0.0.1).
- Bezpečnostní omezení T-050 (jen RTSP/TCP a H.264) platí beze změny – test.

## Akceptační kritéria
- [ ] První `dotnet build` na Linuxu (bez `-p:LayerPeekFFmpegEnabled=false`) připraví knihovny FFmpeg podle rozhodnutí a
      další build je bere z cache
- [ ] Okno kamery, náhled v Nastavení, snímek, nahrávání, dashcam a timelapse fungují na Linuxu proti simulátoru
- [ ] Testy `LayerPeek.Camera.FFmpeg.Tests` na Linuxu běží (nepřeskakují se) a procházejí
- [ ] `FFmpeg.targets` na Windows a macOS beze změny chování (CI)
- [ ] Licence FFmpeg (LGPL) pro Linux uvedená v okně licencí a v balíčku; konfigurace buildu bez GPL/nonfree ověřená
      (`ffmpeg -version` / `avformat_configuration()` v testu)
- [ ] `docs/prerequisites.md` a `docs/architecture.md` doplněné
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Vlastní build vs. systémové FFmpeg** (blokuje úkol). (a) Vlastní minimální LGPL build ze zdrojů (stejná verze a
   konfigurace jako Windows/macOS, malá útočná plocha bez externích knihoven, nezávislé na distribuci – důvody T-202;
   prodlouží první build, potřebuje kompilátor a nasm); (b) systémové knihovny (menší balíček, bezpečnostní aktualizace
   z distribuce, ale každá distribuce má jinou major verzi, často s GPL a mnoha kodeky, FFmpeg.AutoGen vázaný na major
   verzi API); (c) (a) pro vydání, (b) volitelně pro balíčky distribucí (AUR). **Doporučení:** (a).
2. **Kamera v prvním vydání pro Linux** – musí být součástí MVP, nebo může první linuxové vydání vyjít bez kamery?
   (rozhodnutí o milníku, viz T-265). **Doporučení:** s kamerou, pokud (a) projde bez komplikací; jinak MVP bez kamery.

## Poznámky k implementaci
(vyplní agent po dokončení)
