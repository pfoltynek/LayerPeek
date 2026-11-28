---
id: T-262
title: Linux – kamera přes FFmpeg (vlastní minimální LGPL build pro `linux-x64`)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (T-262 otázka 1):** na Linuxu **vždy vlastní minimální LGPL build FFmpeg ze zdrojů**
> (jako T-202 / T-026), nikdy FFmpeg distribuce. Důvod: vazby `FFmpeg.AutoGen` 9.0.1.1 jsou vázané na ABI FFmpeg 9
> (`libavformat` 63, `libavcodec` 63, `libavutil` 61, `libswscale` 10); Ubuntu LTS má starší FFmpeg, Fedora jen
> `ffmpeg-free`.

> **Rozhodnutí uživatele 2026-11-28 (T-262 otázka 2, T-265 otázka 2):** první vydání pro Linux vyjde až po dokončení
> celého rozpadu T-253 až T-271 – kamera je tedy jeho součástí (žádné MVP bez kamery, žádné předběžné vydání).

> **Rozhodnutí uživatele 2026-11-28 (T-264 otázka 1):** build FFmpeg pro vydání běží v buildovacím kontejneru Ubuntu
> 24.04 (glibc 2.39, T-253), lokálně i na CI.

> **Rozhodnutí uživatele 2026-11-28 (upřesnění T-253 otázky 2):** Ubuntu 22.04 se nepodporuje; sdílený buildovací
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
- Build v kontejneru: knihovny pro vydání a CI vznikají v buildovacím kontejneru z T-253 (glibc 2.39), aby běžely na všech
  podporovaných distribucích; běžný `dotnet build` na hostiteli smí skript spustit nativně (pro vývoj) – zapsat, jak se
  liší klíč cache (hostitel vs. kontejner), aby se knihovny z hostitele nedostaly do vydání.
- Načítání systémových knihoven FFmpeg je vyloučené: `FFmpegRuntime` hledá jen knihovny vedle aplikace (test, že se
  nenačte `libavformat` ze systému).
- `FFmpegRuntime` (řádek 82 větev macOS): cesta a pořadí načítání `.so` na Linuxu.
- `ThirdPartyLicenses` / `LICENSE.txt` FFmpeg a zdrojová nabídka LGPL pro linuxové balíčky (obdoba T-202).
- `docs/prerequisites.md` Linux: nativní nástroje pro build (gcc nebo clang, make, nasm, pkg-config) pro Ubuntu/Kubuntu,
  Debian a Arch/CachyOS; doplnit je i do buildovacího kontejneru (T-253).
- Pester testy `build/FFmpeg.Tests.ps1` doplnit o linuxovou větev, pokud ji testují; `build/update-ffmpeg.ps1` musí
  aktualizovat i linuxový skript.
- Zapnuté testy `LayerPeek.Camera.FFmpeg.Tests` na Linuxu proti RTSP simulátoru (`tools/PrusaSimulator`, 127.0.0.1).
- Bezpečnostní omezení T-050 (jen RTSP/TCP a H.264) platí beze změny – test.

## Akceptační kritéria
- [ ] První `dotnet build` na Linuxu (bez `-p:LayerPeekFFmpegEnabled=false`) sestaví knihovny FFmpeg ze zdrojů a další
      build je bere z cache; v buildovacím kontejneru totéž
- [ ] Knihovny z kontejneru nevyžadují glibc novější než 2.39 (`objdump -T`), zapsáno v poznámkách
- [ ] Okno kamery, náhled v Nastavení, snímek, nahrávání, dashcam a timelapse fungují na Linuxu proti simulátoru
- [ ] Testy `LayerPeek.Camera.FFmpeg.Tests` na Linuxu běží (nepřeskakují se) a procházejí
- [ ] `FFmpeg.targets` na Windows a macOS beze změny chování (CI)
- [ ] Licence FFmpeg (LGPL) pro Linux uvedená v okně licencí a v balíčku; konfigurace buildu bez GPL/nonfree ověřená
      (`ffmpeg -version` / `avformat_configuration()` v testu)
- [ ] `docs/prerequisites.md` a `docs/architecture.md` doplněné
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
