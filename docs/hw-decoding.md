# Hardwarové dekódování H.264 kamery – průzkum (spike T-192)

> **Rozhodnutí uživatele 2026-11-12 (T-192, otázky 2–5):** implementovat, nejdřív macOS; volba v Nastavení > Kamera
> „Hardwarové dekódování“ Automaticky / Vypnuto (výchozí Automaticky); Windows (D3D11VA) souběžně, ale výchozí
> software do měření v T-125; rozšířená útočná plocha a paměť navíc přijaty. Podrobnosti v oddílu „Rozhodnutí
> a implementační úkoly“. Text níže je průzkum z 2026-11-11.
>
> **Stav implementace (T-203, 2026-11-12):** hotový sdílený základ a VideoToolbox na macOS. Model nastavení
> `AppSettings.CameraHardwareDecoding` (`Automatic` / `Off`), pravidlo podle OS `HardwareDecoderSelection`, hardwarová
> cesta v `FFmpegDecoder` (jen okno kamery, `av_hwframe_map` jen splatných snímků, kopie při selhání mapování, návrat
> k softwaru od dalšího klíčového snímku, 2 selhání za sebou → software do konce běhu nebo změny volby), build macOS
> s `h264_videotoolbox`, vývojový přepínač `LAYERPEEK_TEST_HW_DECODER` (Debug, testovací režim). Uložená změna volby
> se projeví od dalšího klíčového snímku (T-204, otázka 2). Popis v [architecture.md](architecture.md), oddíl
> „Hardwarové dekódování kamery“, rychlá kontrola úspory v T-203 („Poznámky k implementaci“). Zbývá: UI volby (T-204),
> podrobné měření a ověření na Macu (T-205), Windows D3D11VA (T-206).
>
> **Ověření na Macu (T-205, 2026-11-12):** Release Native AOT `LayerPeek.app` s hardened runtime, VideoToolbox funguje
> bez nového entitlementu. Instrukce aplikace + `VTDecoderXPCService` klesnou o 50–67 %, doba CPU nevzroste, paměť
> +13 / +22 MB na stream (720p / 1080p), obraz bit po bitu stejný jako ze softwaru, zpoždění paket → snímek nejvýš
> +1,4 ms. Podrobně oddíl „Výsledky implementace (T-205)“ na konci.
>
> **Windows – D3D11VA (T-206, 2026-11-15):** hotové za vývojovým přepínačem `LAYERPEEK_TEST_HW_DECODER=d3d11va` (Debug),
> `Automatic` na Windows dál software. Snímky D3D11 FFmpeg 9.0 namapovat neumí, kopírují se do jednoho opakovaně
> použitého snímku. Orientační měření na vývojovém PC (Ryzen 7 3800X, RTX 4060, jen dekodér bez okna aplikace): v okně
> kamery 720p **2,6× víc cyklů** než software, v malém náhledu +8 až +18 %, paměť procesu +~100 MB – na tomto počítači
> se D3D11VA nevyplatí. Podrobně oddíl „Výsledky implementace (T-206)“ na konci, plné měření T-125 (2ah).

Stav 2026-11-11 (architekt, Mac mini M2 Pro, 10 jader, macOS 27.2, .NET SDK 11.0.100, Debug JIT). Rozhodnutí uživatele
2026-11-11: **„ano, zkoumat – nejdřív měřit“**. Prototypy běžely jen mimo repozitář: benchmark v C a dočasná sonda
v `FFmpegDecoder` v odděleném worktree, který byl po měření smazán. **Produktový kód ani build se nezměnily.** Windows
je jen rozbor, měření tam patří do T-125.

## Shrnutí

- **Dekódování H.264 je po T-184, T-185 a T-195 pořád největší část zátěže kamery:** 53–58 % instrukcí procesu
  u normálního okna 720p, 50–52 % u 1080p a 67–69 % u malého náhledu. Malý náhled dekóduje všech 25 snímků/s, i když
  zobrazí jen 10.
- **VideoToolbox (macOS) ušetří 45–63 % instrukcí celé aplikace.** Počítá se i pomocný proces `VTDecoderXPCService`,
  ve kterém macOS dekódování řídí. Normální okno 720p: 0,41–0,45 → 0,21–0,22 G instr./s, 1080p: 1,04–1,08 → 0,55–0,56,
  malý náhled 720p: 0,35 → 0,18, 1080p: 0,78 → 0,29.
- **Doba CPU klesne méně, než by odpovídalo instrukcím:** u normálního okna 720p skoro vůbec (21,7 % → 16,5 % aplikace
  + 4,5 % pomocného procesu), u 1080p o ~15 %, u malého náhledu o 5 % (720p) a 35 % (1080p). Pomocný proces stojí
  ~4,5 % jádra při velmi malém počtu instrukcí, protože čeká na hardware. **Odhad energie CPU** (`ri_energy_nj`) klesne
  o 20–40 % (720p) a 40–50 % (1080p). Energii samotného hardwarového dekodéru (blok AVD) bez `sudo` změřit nejde.
- **Kopie snímku z paměti GPU úsporu nesní:** na Apple Silicon je paměť sdílená. `av_hwframe_transfer_data` (NV12) stojí
  0,7 M instrukcí na snímek 720p (2,2 M u 1080p) a `av_hwframe_map` bez kopie skoro nic. Převod NV12 → BGRA stojí stejně
  jako převod YUV 4:2:0 → BGRA dnes.
- **Build:** macOS potřebuje dva přepínače configure (`--enable-videotoolbox --enable-hwaccel=h264_videotoolbox`).
  Licence zůstává LGPL 3, knihovny jsou větší o 27 KB a build trvá o ~4 s déle. **Windows build BtbN už D3D11VA, DXVA2,
  D3D12VA, NVDEC, QSV i Vulkan obsahuje**, takže tam se build nemění. AOT: jen funkce FFmpeg, které vazby už mají, a jeden
  callback `[UnmanagedCallersOnly]`. Žádný nový balíček.
- **Doporučení: vyplatí se, nejdřív na macOS** (VideoToolbox s `av_hwframe_map`), s automatickým návratem
  k softwarovému dekódování. Windows (D3D11VA) až po měření na Windows. Uživatel 2026-11-12 implementaci schválil,
  úkoly T-203 až T-206 (oddíl „Rozhodnutí a implementační úkoly“).

## Postup měření

Metrika jsou **instrukce procesu za sekundu** (`proc_pid_rusage`, `RUSAGE_INFO_V6`, `ri_instructions`) jako v T-195.
CPU v % je na Apple Silicon zavádějící: podle podílu výkonných (P) a úsporných (E) jader se stejná práce liší až 3×.
V měření níže měl týž benchmark 2–13 % CPU podle podílu P-jader, instrukce se mezi opakováními lišily o < 1,5 %.
CPU % a odhad energie (`ri_energy_nj`, energie CPU přiřazená procesu) uvádím jen doplňkově. `powermetrics` potřebuje
`sudo` (nepoužito). IOReport bez práv roota vrací v této verzi macOS u skupiny „Energy Model“ nuly a kanál dekodéru
(AVD) v ní stejně není, jen enkodér (AVE).

**Pomocný proces:** VideoToolbox dekóduje H.264 v procesu `VTDecoderXPCService`, který macOS spustí pro každého klienta.
Jeho instrukce a CPU se **počítají do výsledku**, jinak by úspora vypadala větší, než je. Proces se přiřazuje přes
`responsibility_get_pid_responsible_for_pid` a jen pokud vznikl během běhu. Stejný proces má i animovaná tapeta zamčené
obrazovky (`WallpaperAerialsExtension`) a bez tohoto filtru by se do měření přimíchal.

**Knihovny:** dva buildy FFmpeg 9.0.2 z oficiálního tarballu (SHA256 ověřený, stejný jako v `build/FFmpeg.targets`):
`build/macos/build-ffmpeg.sh` beze změny (SW) a jeho kopie s `--enable-videotoolbox --enable-hwaccel=h264_videotoolbox`
(VT). Softwarové dekódování je s oběma buildy stejné (9,406 / 9,401 M instr./snímek).

**Klipy:** stejné jako v T-195. Úsek z `~/LayerPeek-samples/clips/coreone-20261103-1905-60s.mp4` přepočtený na
1280 × 720 (1,1 Mb/s) a 1920 × 1080 (2,4 Mb/s), libx264 Constrained Baseline, GOP 50, 25 fps, `yuvj420p` (plný rozsah,
BT.709 jako Buddy3D).

**A. Benchmark dekodéru (C, odkaz na knihovny výše):** čte surový H.264 ze souboru, dekóduje stejně jako `FFmpegDecoder`
(`thread_count = 1`, `AV_CODEC_FLAG_LOW_DELAY`) v tempu 25 snímků/s (751 snímků, 30 s) a převádí jako `BgraConverter` /
`GrayscaleConverter` (`SWS_BILINEAR`, dvouprůchodové zmenšení, barevný prostor a rozsah streamu). Varianty dekódování:
`sw` (software), `vtraw` (VideoToolbox, snímek zůstane v paměti GPU – spodní mez), `vt` (+ `av_hwframe_transfer_data`
do NV12), `vtmap` (+ `av_hwframe_map` bez kopie), `vtbgra` (VideoToolbox rovnou vydává BGRA, pak jedna kopie).
2 kola, zátěž stroje před během ≤ 6 (load average na 10 jader). Opakování se lišila o < 1,5 %.

**B. Aplikace (sonda, necommitnutá):** `FFmpegDecoder` podle proměnné prostředí otevře dekodér s
`AV_HWDEVICE_TYPE_VIDEOTOOLBOX` (`get_format` vybere `AV_PIX_FMT_VIDEOTOOLBOX`). Snímek se stáhne (`vt`) nebo namapuje
(`vtmap`) **jen tehdy, když se převádí**, a dál jde beze změny přes `BgraConverter` / `GrayscaleConverter` (NV12 obojí
umí). Do výstupu aplikace se nakopírovaly knihovny VT. Simulátor (`tools/PrusaSimulator`, scénář `idle`, `--fps 25`,
klipy výše, porty 18492 / 18566) a aplikace v izolovaném testovacím režimu jako v T-195 (`LAYERPEEK_TEST_DATA_DIR`
v dočasné složce, přípona instance, `test-secrets.txt`). Skutečný profil uživatele zůstal netknutý. Okno se otevíralo
příkazem instance `camera:sim`. Normální okno s obrazem v plném rozlišení (720p: 640 × 360 DIP = 1280 px, 1080p:
960 × 540 DIP = 1920 px, Retina 2×) a malý náhled (výchozí 10 fps). Po 15 s zahřátí 30 s měření, 2 kola, pořadí
střídané. Sonda hlásila 25,0 dekódovaných snímků/s (malý náhled 10 převedených/s) a `nv12` u VT. Displej probuzený
(`caffeinate -d -u`), obrazovka zamčená jako v T-195. Rozptyl normálního okna mezi koly byl tentokrát ~10 % (720p SW
0,446 / 0,405), proto uvádím obě kola.

## Výsledky A – benchmark (M instrukcí na snímek, aplikace + pomocný proces)

| Krok | 720p SW | 720p VT | 1080p SW | 1080p VT |
|---|---|---|---|---|
| dekódování (VT: snímek zůstane v GPU, `vtraw`) | **9,44** | **2,96** (0,89 + 2,07 pomocný) | **21,56** | **3,20** (0,96 + 2,24) |
| + stažení do NV12 (`av_hwframe_transfer_data`) | – | +0,69 | – | +2,20 |
| + namapování bez kopie (`av_hwframe_map`) | – | ~0 | – | ~0 |
| převod plného rozlišení do BGRA | +1,89 (YUV 4:2:0) | +1,87 (NV12) | +4,22 | +4,13 |
| převod do 640 × 360 (dva průchody, malý náhled) | +4,94 | +5,06 | +14,72 | +14,88 |
| šedotón 320 × 180 z jasové složky (detekce) | +3,00 | +3,06 | +6,45 | +6,51 |
| **celá cesta plné rozlišení: SW / `vt` / `vtmap` / `vtbgra`** | **11,33** | 5,52 / **4,83** / 6,22 | **25,78** | 9,50 / **7,37** / 10,39 |
| totéž v G instr./s při 25 fps | 0,283 | 0,138 / **0,121** / 0,155 | 0,645 | 0,237 / **0,184** / 0,260 |

- VideoToolbox sníží instrukce samotného dekódování o 69 % (720p) a 85 % (1080p). Celá cesta s převodem pro okno
  v plném rozlišení klesne o 57 % / 71 % (`vtmap`).
- `vtbgra` (barevný převod ve VideoToolboxu) vychází **hůř** než NV12 + swscale: kopie 4 B/px místo 1,5 B/px a pomocný
  proces má víc práce. Nedoporučuji.
- Zmenšení pro malý náhled a šedotón stojí z NV12 stejně jako z YUV 4:2:0. T-184 / T-195 (práh zmenšení) a T-189
  (jasová rovina) tedy platí beze změny.
- Doplňkově, 1. kolo: CPU 720p SW 3,8 % / `vtmap` 8,5 % jádra (P-jádra 89 % / 35 %), odhad energie 104 / 26 mW. Že má
  méně instrukcí vyšší CPU %, je vliv P/E jader, ne práce. Proto rozhodují instrukce.

## Výsledky B – aplikace (G instr./s, kolo 1 / kolo 2)

| Scénář | SW | VT (`transfer`) | VT (`map`) | úspora `map` |
|---|---|---|---|---|
| bez okna kamery (jen sledování, 720p simulátor) | 0,031 / 0,032 | – | – | – |
| normální okno 720p | 0,446 / 0,405 | 0,258 / 0,221 | **0,223 / 0,214** | **−49 %** |
| malý náhled 720p (10 fps) | 0,350 / 0,355 | 0,183 / 0,182 | **0,176 / 0,176** | **−50 %** |
| normální okno 1080p | 1,083 / 1,043 | 0,582 / 0,558 | **0,558 / 0,549** | **−48 %** |
| malý náhled 1080p (10 fps) | 0,782 / – | 0,296 / 0,292 | **0,286 / 0,286** | **−63 %** |

Z toho pomocný proces VT: 0,038 G/s (720p) a 0,042 G/s (1080p), tj. ~1,5–1,7 M instrukcí na snímek. Podíl dekódování
na zátěži (benchmark SW 0,236 / 0,539 G/s ku aplikaci): normální okno 53–58 % (720p) a 50–52 % (1080p), malý náhled
67 % / 69 %.

**Doplňkové veličiny (kolo 1 / kolo 2; podíl P-jader 4–20 %, převážně E-jádra):**

| Scénář | CPU SW | CPU VT `map` (aplikace + pomocný) | energie CPU SW | energie CPU VT `map` | paměť VT proti SW |
|---|---|---|---|---|---|
| normální okno 720p | 21,6 / 21,8 % | 16,4 + 4,5 / 16,5 + 4,4 % | 64 / 48 mW | 40 / 36 mW | footprint aplikace −3 až −9 MB, pomocný proces +17,5 MB |
| malý náhled 720p | 14,7 / 15,2 % | 9,7 + 4,5 / 10,0 + 4,5 % | 36 / 36 mW | 29 / 28 mW | −5 MB, +18,8 MB |
| normální okno 1080p | 39,8 / 42,8 % | 30,0 + 4,7 / 31,2 + 4,9 % | 158 / 131 mW | 93 / 83 mW | −11 až +4 MB, +32,9 MB |
| malý náhled 1080p | 25,6 % | 11,7 + 4,9 / 11,4 + 4,8 % | 76 mW | 38 / 41 mW | −12 MB, +35,8 MB |

RSS aplikace se mezi SW a VT liší o 1–3 MB. Celková paměť (aplikace + pomocný proces) je s VT **o ~10–25 MB vyšší**.

## Rozbor buildu

### macOS (vlastní build ze zdrojů, T-026)

- Do `CONFIGURE_FLAGS` v `build/macos/build-ffmpeg.sh` přibude `--enable-videotoolbox --enable-hwaccel=h264_videotoolbox`.
  Nutné explicitně, protože build má `--disable-autodetect` a `--disable-everything`. Klíč cache v `build/FFmpeg.targets`
  zahrnuje obsah skriptu, takže se po změně sestaví nová cache sama.
- **Licence:** configure dál hlásí „License: LGPL version 3 or later“ (kontrola ve skriptu projde). VideoToolbox není
  v seznamech GPL ani nonfree, je to systémový framework (stejně jako dnes `libSystem`).
- **Závislosti:** všechny čtyři knihovny navíc linkují `/System/Library/Frameworks/{VideoToolbox,CoreMedia,CoreVideo,
  CoreFoundation,CoreServices}`. Kontrola cizích závislostí v `build-ffmpeg.sh` je povoluje (`/System/Library/`).
  Entitlementy ani podpis se nemění, VideoToolbox žádné oprávnění nepotřebuje.
- **Velikost:** `libavcodec` 1 621 608 → 1 624 952 B (+3,3 KB), `libavutil` 719 352 → 742 648 B (+23 KB), ostatní beze
  změny. Celkem +27 KB (+0,6 % knihoven FFmpeg).
- **Doba buildu:** 30,6 s → 34,3 s (jedno měření, souběžně běželi jiní agenti, rozdíl je zhruba v šumu). Jde o jednorázový
  build cache.

### Windows (BtbN LGPL shared, T-014)

Statická kontrola připnutého `ffmpeg-n9.0.2-39-g7adfbe40dc-win64-lgpl-shared-9.0.zip` (SHA256 sedí s
`build/FFmpeg.targets`, nic se nespouštělo): `avcodec-63.dll` obsahuje hwaccel `h264_d3d11va`, `h264_d3d11va2`,
`h264_dxva2`, `h264_d3d12va`, `h264_nvdec`, `h264_vulkan` a dekodéry `h264_qsv`, `h264_cuvid`, `h264_amf`. Konfigurace
BtbN je `--enable-version3` (LGPL 3) bez `--disable-autodetect`, D3D11VA / DXVA2 / D3D12VA se tedy zapnou automaticky
([variants/defaults-lgpl.sh](https://github.com/BtbN/FFmpeg-Builds/blob/master/variants/defaults-lgpl.sh),
[scripts.d](https://github.com/BtbN/FFmpeg-Builds/tree/master/scripts.d)). **Build se na Windows nemění**, chybí jen kód.
Pro LayerPeek dává smysl jen D3D11VA: funguje na každé GPU s ovladačem WDDM. NVDEC, QSV a AMF jsou vázané na výrobce
GPU a `codec_whitelist` je dnes stejně vylučuje.

Doplněno 2026-11-12: build BtbN nahradí T-202 (vlastní minimální LGPL build FFmpeg pro Windows). Ten musí
D3D11VA (`h264_d3d11va`) obsahovat; ověří to T-206.

Doplněno 2026-11-15 (T-202): vlastní build Windows (`build/windows/build-ffmpeg.sh`) má `--enable-d3d11va
--enable-hwaccel=h264_d3d11va,h264_d3d11va2`. Pro `av_hwdevice_ctx_create` / `hw_device_ctx` (hwcontext `d3d11va`,
`AV_PIX_FMT_D3D11`) je potřeba `h264_d3d11va2`; `h264_d3d11va` je starší API s vlastním `ID3D11VideoContext` aplikace
(`AV_PIX_FMT_D3D11VA_VLD`, bez typu zařízení). `FFmpegRuntime.HasHardwareDecoder(D3D11VA)` vrací `true`, jediný typ
zařízení v buildu je `d3d11va` (test `FFmpegWindowsBuildTests`). DXVA2, D3D12VA, NVDEC, QSV ani AMF build nemá.

Doplněno 2026-11-15 (T-225): build `win-arm64` (křížový překlad s llvm-mingw) má stejný řádek configure včetně
`--enable-d3d11va --enable-hwaccel=h264_d3d11va,h264_d3d11va2` (rozhodnutí uživatele 2026-11-12: stejná sada funkcí jako
`win-x64`). Na x64 se ARM64 DLL načíst nedají, proto je ověřené jen bez načtení: řádek configure v `avcodec-63.dll`
a řetězec `h264_d3d11va2` (Pester `build/FFmpeg.Tests.ps1`). Zda D3D11VA na ARM64 zařízení opravdu dekóduje (ovladače
GPU Qualcomm Adreno a další), nebo aplikace spadne zpět na software, **neověřeno – T-227**.

### AOT a interop

Všechno potřebné je ve stávajících vazbách FFmpeg.AutoGen 9.0.1.1 (`[DllImport]`, už ověřené pro AOT):
`av_hwdevice_ctx_create`, `AVCodecContext.hw_device_ctx`, `av_hwframe_transfer_data`, `av_hwframe_map`, `av_buffer_unref`.
`get_format` je ukazatel na funkci `[UnmanagedCallersOnly]` jako dnešní callback přerušení. Sonda se přeložila s nulou
varování. Žádný nový balíček, žádná reflexe.

## Rizika a vazby

- **Návrat k softwaru (fallback):** `get_format` musí vybrat softwarový formát, když hardwarový chybí nebo selže jeho
  inicializace (FFmpeg pak `get_format` zavolá znovu bez něj). Chyba za běhu (Windows: ztráta zařízení D3D11 po spánku,
  změně GPU nebo aktualizaci ovladače, vzdálená plocha nebo VM bez GPU) se projeví chybou dekódování. Dekodér se pak musí
  znovu otevřít softwarově, nejlépe s pamětí „hardware na tomto streamu selhal“, aby se nepřepínal pořád dokola.
  VideoToolbox umí ztracenou relaci (`kVTInvalidSessionErr`, např. po spánku) obnovit sám
  ([libavcodec/videotoolbox.c](https://github.com/FFmpeg/FFmpeg/blob/release/9.0/libavcodec/videotoolbox.c), `reconfig_needed`).
- **Rozdíly ovladačů a OS:** Windows (iGPU vs. dedikovaná GPU, staging textura přes PCIe, synchronní `Map` v
  [hwcontext_d3d11va.c](https://github.com/FFmpeg/FFmpeg/blob/release/9.0/libavutil/hwcontext_d3d11va.c)) může dopadnout
  jinak než sdílená paměť Apple Silicon. Na Windows `av_hwframe_map` z D3D11 vyžaduje mapovatelné textury. Úspora na
  Windows je proto **neověřená** a měření patří do T-125.
- **Formát snímku NV12 → BGRA:** VideoToolbox vrací NV12 (u Buddy3D plný rozsah, BT.709, sonda ověřila). `BgraConverter`
  (bez zmenšení i dvouprůchodové zmenšení) a `GrayscaleConverter` (rovina Y) ho zpracují beze změny kódu. Ověřit je
  potřeba jen barvy proti SW (stejný převod swscale, jen vstupní formát se liší).
- **T-184 / T-195 (zmenšení pro zobrazení):** beze změny, ceny převodů z NV12 jsou stejné. Práh 70 / 75 % platí dál.
- **T-185 (vynechané snímky malého náhledu):** s VT stojí nepřevedený snímek jen dekódování v hardwaru. Proto má malý
  náhled největší úsporu (−50 / −63 %). Stahovat nebo mapovat se musí **jen splatné snímky**, sonda to tak dělala.
- **T-189 / T-153 (detekce):** šedotón z NV12 funguje stejně (rovina Y). Samostatné dekódování klíčového snímku (flush →
  IDR → drain → flush) se s VT **netestovalo**. U řídkých vzorků (bez okna) hardware nic neušetří a otevření relace VT
  stojí víc, proto doporučuji pro tuto cestu software ponechat.
- **Bezpečnost (T-050; přijato uživatelem 2026-11-12, viz „Bezpečnost a paměť – rozhodnutí“):** s VT parsuje bitstream dál FFmpeg (hlavičky, `codec_whitelist` platí). Data řezů ale navíc
  zpracuje systémový dekodér Apple (pomocný proces v sandboxu a ovladač v jádře). Útočná plocha se tak rozšíří
  o ovladač hardwarového dekodéru, v minulosti s aktivně zneužitými chybami (např. AppleAVD, CVE-2022-22675, opraveno
  v macOS 12.3.1). Proti tomu chrání hlavně aktualizace OS. Na Windows totéž platí pro ovladač GPU (DXVA).
- **Paměť:** +10–25 MB celkem (pomocný proces 17–36 MB). Při několika současných kamerách roste s počtem relací.
- **Zpoždění:** VT dekóduje synchronně (FFmpeg čeká na snímek). Sonda neukázala pokles fps (25,0). Zpoždění se
  neměřilo.
- **Testy:** hardware v CI ani v headless testech nemusí být. Testy dekodéru musí běžet i se softwarem (např. přepínač
  „vynutit software“) a cesta VT potřebuje vlastní test, který se bez hardwaru přeskočí.

## Odhad pracnosti

| Část | Kdo | Odhad |
|---|---|---|
| macOS build (2 přepínače, test příznaků v `build-ffmpeg.sh` / `update-ffmpeg.ps1`, `docs/prerequisites.md`) | core-dev | malé, do 1 h |
| `FFmpegDecoder`: hwaccel VT s `av_hwframe_map`, `get_format` s fallbackem, převod jen splatných snímků, znovuotevření v SW po chybě, klíčové snímky detekce dál v SW, testy (VT i vynucený SW), měření | core-dev | 1 sezení |
| volitelně nastavení „Hardwarové dekódování“ (texty 8 jazyků, manuály) – podle rozhodnutí uživatele | ui-dev | 0,5 sezení |
| Windows D3D11VA (stejný kód, jiný typ zařízení, ztráta zařízení), ověření a měření na Windows | core-dev + T-125 | 0,5 sezení + ověření na Windows |

## Doporučení

**Vyplatí se, na macOS hned, na Windows po změření.** S VideoToolboxem klesnou instrukce aplikace s otevřenou kamerou
na polovinu (malý náhled 1080p na třetinu) a odhad energie CPU o 20–50 %. Build se změní o dva přepínače (+27 KB)
a interop zůstane v mezích AOT. Úspora doby CPU je menší (0–35 %), protože pomocný proces systému čeká na hardware.
Navrhuji:

1. macOS: VideoToolbox s `av_hwframe_map` (bez kopie) pro plné dekódování (okno kamery), software jako fallback
   a pro samostatné klíčové snímky detekce. Výchozí stav (zapnuto / vypnuto / nastavení) rozhodne uživatel.
2. Windows: stejná abstrakce s D3D11VA, ale výchozí stav až podle měření v T-125. Do té doby software.
3. `vtbgra` (převod barev ve VideoToolboxu) nepoužívat, vychází hůř.

Rozhodnutí uživatele a implementační úkoly jsou v následujícím oddílu.

## Rozhodnutí a implementační úkoly

Uživatel 2026-11-12 rozhodl otázky 2–5 z T-192:

| Otázka | Rozhodnutí |
|---|---|
| 2. Implementovat? | Ano, **nejdřív macOS**: VideoToolbox s `av_hwframe_map`, software jako fallback a pro samostatné klíčové snímky detekce. |
| 3. Výchozí stav a volba | Zapnuto s volbou v Nastavení > Kamera: „Hardwarové dekódování“ **Automaticky** (výchozí) / **Vypnuto**. Texty v 8 jazycích a všechny příručky. |
| 4. Windows | Souběžně (D3D11VA), ale na Windows výchozí **software**, dokud ho T-125 nezměří. Závisí na T-202 (vlastní LGPL build FFmpeg pro Windows místo BtbN, s D3D11VA). |
| 5. Bezpečnost a paměť | Přijato: rozšířená útočná plocha (systémový hardwarový dekodér a ovladač GPU) a +10–25 MB na stream. Pojistkou je „Vypnuto“. |

**Výchozí stav podle OS:** uložená hodnota je na obou OS stejná (`Automatic`, výchozí). Co „Automaticky“ znamená,
určuje jediné pravidlo v `Camera.FFmpeg` (T-203): macOS → VideoToolbox, Windows → software. Po měření v T-125
a rozhodnutí uživatele se na Windows změní jen toto pravidlo (D3D11VA), uložené nastavení se nemigruje. „Vypnuto“
znamená vždy software. Pro měření na Windows zapne D3D11VA vývojový přepínač `LAYERPEEK_TEST_HW_DECODER=d3d11va`
(jen Debug, testovací režim). Jestli se volba na Windows do přepnutí zobrazuje, je otázka 1 v T-204.

| Úkol | Obsah | Platforma | Owner |
|---|---|---|---|
| T-203 | sdílený základ: model nastavení v Core, pravidlo podle OS, hwaccel v `FFmpegDecoder` (`get_format`, `av_hwframe_map`, jen splatné snímky, návrat k softwaru, klíčové snímky v SW), macOS build s VideoToolboxem, testy | all (doporučeno na Macu) | core-dev |
| T-204 | volba v Nastavení > Kamera, 8 jazyků, příručky, snímky | all | ui-dev |
| T-205 | macOS – měření a ověření produktového kódu (AOT, kvalita obrazu, zpoždění, spánek, dvě kamery) | macos | core-dev |
| T-206 | Windows – D3D11VA nad T-202 a T-203, ztráta zařízení, příprava měření pro T-125 | windows | core-dev |

Priorita P2, není to bloker vydání 1.0.0 (výchozí software je dnešní stav a funguje).

### Bezpečnost a paměť – rozhodnutí

- **Útočná plocha (doplněk k T-050):** bitstream z kamery je nedůvěryhodný. FFmpeg ho dál parsuje sám (hlavičky,
  `protocol_whitelist` / `format_whitelist` / `codec_whitelist` z T-050 platí beze změny), data řezů ale při
  hardwarovém dekódování zpracuje navíc systémový dekodér: na macOS `VTDecoderXPCService` (sandbox) a ovladač AVD
  v jádře, na Windows uživatelská a jaderná část ovladače GPU (D3D11VA / DXVA). Chyby v nich se v minulosti zneužívaly
  (např. AppleAVD, CVE-2022-22675). Ochranou jsou aktualizace OS a ovladačů; LayerPeek je neopravuje. Uživatel tuto
  plochu 2026-11-12 přijal.
- **Pojistka:** „Vypnuto“ vrátí stav před T-203 (jen software, žádný systémový dekodér). Samostatné klíčové snímky
  detekce, test kamery a jednorázový snímek jdou vždy softwarem, takže bez otevřeného okna kamery se systémový dekodér
  nepoužije vůbec.
- **Paměť:** +10–25 MB na stream (macOS: pomocný proces 17–36 MB, aplikace o 3–12 MB méně); relace existuje jen
  při plném dekódování a uvolní se po zavření okna. Mez pro ověření v T-205: ≤ 40 MB na stream.

### Windows – měření pro přepnutí výchozího stavu

Body jsou v T-125, oddíl 2ah (z T-206). Měří se D3D11VA (`LAYERPEEK_TEST_HW_DECODER=d3d11va`, Debug) proti
„Vypnuto“:

- **Metriky:** cykly procesu (`QueryProcessCycleTime`; Windows nemá snadno dostupné instrukce procesu, uživatelská část
  ovladače GPU ale běží v procesu aplikace), CPU % procesu, využití enginu GPU „Video Decode“
  (`\GPU Engine(*engtype_VideoDecode)\Utilization Percentage`), paměť (private bytes, working set,
  `\GPU Process Memory(*)\Dedicated Usage` a `Shared Usage`), dekódované a převedené snímky/s.
- **Scénáře:** bez okna kamery, normální okno 720p a 1080p (100 % DPI, plné rozlišení), malý náhled 720p a 1080p
  (10 fps); simulátor s klipy z T-192, 15 s zahřátí, 30 s měření, 2 kola se střídaným pořadím; integrovaná
  i dedikovaná GPU, pokud jsou k dispozici; `av_hwframe_map` proti `av_hwframe_transfer_data` jen tehdy, až FFmpeg
  textury D3D11 namapovat umí (9.0 neumí, viz „Výsledky implementace (T-206)“; hlídá to test
  `HardwareDecodingD3D11VATests.FFmpegCannotMapD3D11Frames`).
- **Postup na Windows:** aplikace Debug v izolovaném testovacím režimu (T-044: dočasná složka, přípona instance),
  v `settings.json` buď `"cameraHardwareDecoding": "Off"`, nebo bez hodnoty + `LAYERPEEK_TEST_HW_DECODER=d3d11va`;
  v logu musí být „Camera video decoding: d3d11va.“, resp. „… software (turned off in the settings).“. Čítače GPU podle
  PID procesu: `Get-Counter "\GPU Engine(pid_<pid>_*engtype_VideoDecode)\Utilization Percentage"`, `"\GPU Process
  Memory(pid_<pid>_*)\Dedicated Usage"` a `Shared Usage` (součet přes instance, vzorek 1 s). Cykly a dobu CPU nejlépe
  z procesu samotného nebo přes `QueryProcessCycleTime` na jeho handle; private bytes a working set z `Get-Process`.
- **Robustnost:** spánek / probuzení, `Win+Ctrl+Shift+B` (restart ovladače grafiky), vzdálená plocha, VM bez GPU –
  vždy obraz, případně návrat k softwaru.
- **Návrh meze pro přepnutí (rozhoduje uživatel):** cykly procesu −30 % a víc v normálním okně i malém náhledu na každé
  změřené GPU, doba CPU nevzroste, paměť navíc ≤ 50 MB na stream, v robustních scénářích žádná trvalá chyba. Splněno →
  uživatel rozhodne o přepnutí (nový úkol: pravidlo, příručky, případně zobrazení volby na Windows). Nesplněno →
  na Windows zůstává software.

## Výsledky implementace (T-205)

Stav 2026-11-12 (core-dev, Mac mini M2 Pro, 10 jader, macOS 27.2, .NET SDK 11.0.100). Měřil se **produktový kód**
(T-203 / T-204) v **Release Native AOT** buildu, ne sonda jako v T-192.

### Postup

- **Build:** `dotnet publish src/LayerPeek.App -c Release -r osx-arm64` (bez varování trim / AOT), z něj `LayerPeek.app`
  funkcemi vydání (`New-MacAppBundle`, `Invoke-MacAdHocSign`: ad-hoc podpis s hardened runtime a entitlementem
  `disable-library-validation` z T-108). `Get-MacSignatureProblems` a `Get-MacHardenedRuntimeProblems` bez nálezu
  (`flags=0x10002(adhoc,runtime)`). Spouštěl se `Contents/MacOS/LayerPeek` z bundlu s `--layerpeek-smoke-skip-notification-center`.
- **Profil uživatele:** Release nemá testovací režim (`LAYERPEEK_TEST_DATA_DIR` a příkazy instance jsou jen v Debug).
  Proto stejně jako T-191 a `scripts/aot-smoke.ps1`: profil aplikace se na dobu měření odsunul žurnálovanými funkcemi
  `Backup-SmokeProfile` / `Restore-SmokeProfile`, každý běh zapsal vlastní `settings.json` a po běhu se smazal. Po
  obnovení byl profil stejný jako před měřením (seznam souborů s velikostí a časem změny), registrace bundlu
  v LaunchServices se zrušila (`lsregister -u`).
- **Heslo bez Klíčenky:** jako v T-191 se aplikace připojuje přes proxy na `127.0.0.1`, která přidá `X-Api-Key`.
- **Okno kamery bez testovacích příkazů:** automatika T-151 (`camera-windows.json` s `autoClosed`, okno se otevře, jakmile
  je tiskárna online). Normální okno 640 × 360 DIP (720p) a 960 × 540 DIP (1080p), tj. plné rozlišení na Retina 2×,
  malý náhled ve výchozí velikosti a 10 fps. Bez okna kamery = tiskárna s kamerou, okno zavřené.
- **Simulátor a klipy jako T-192:** `tools/PrusaSimulator`, scénář `idle`, `--fps 25`, klipy 1280 × 720 (1,1 Mb/s)
  a 1920 × 1080 (2,4 Mb/s) z `coreone-20261103-1905-60s.mp4` (libx264 Constrained Baseline, GOP 50, plný rozsah, BT.709).
  Interval dotazování 2 s, notifikace a kontrola aktualizací vypnuté.
- **Měření:** volba v `settings.json` (`"cameraHardwareDecoding": "Off"` / bez hodnoty = `Automatic`), 15 s zahřátí od
  řádku logu „Camera video decoding“, 30 s měření, 2 kola se střídaným pořadím, zátěž před během 1,1–3,1 (mez ≤ 6).
  `proc_pid_rusage` (`RUSAGE_INFO_V6`): `ri_instructions` (hlavní metrika), čas CPU, podíl P-jader, `ri_energy_nj`,
  `phys_footprint` (medián za 30 s). `VTDecoderXPCService` se počítá jen tehdy, když má stejný odpovědný proces
  (`responsibility_get_pid_responsible_for_pid`) a nespouštěl se před aplikací (proces tapety zamčené obrazovky ne).
- **Obrazovka zamčená** (`CGSSessionScreenIsLocked`), displej probuzený (`caffeinate -d -u`), jako v T-191 a T-192.
- **Kvalita, zpoždění, snímky/s, přepnutí za běhu:** pomocný program ve scratchpadu (mimo repozitář) nad veřejným API
  `FFmpegCameraFeedFactory` / `ICameraFeed.ReadAsync` s poptávkou jako okno kamery (`DisplaySize`, bez plného
  rozlišení; malý náhled s `RequestDisplay` po 100 ms), Release JIT. Že i tento program dekóduje v hardwaru, potvrdil
  jeho `VTDecoderXPCService` (0,038 G instr./s jako v aplikaci).

### A/B – aplikace (Release AOT, kolo 1 / kolo 2)

Instrukce (G instr./s, aplikace + `VTDecoderXPCService`):

| Scénář | Off | Automatic (aplikace + VT) | Automatic celkem | rozdíl |
|---|---|---|---|---|
| bez okna kamery (jen sledování) | 0,00101 / 0,00112 | 0,00110 / 0,00101 + 0 | 0,00110 / 0,00101 | −0,9 % |
| normální okno 720p | 0,370 / 0,371 | 0,144 + 0,038 / 0,144 + 0,038 | **0,182 / 0,182** | **−50,9 %** |
| malý náhled 720p (10 fps) | 0,320 / 0,322 | 0,096 + 0,038 / 0,096 + 0,038 | **0,134 / 0,134** | **−58,3 %** |
| normální okno 1080p | 0,982 / 0,996 | 0,445 + 0,042 / 0,457 + 0,042 | **0,487 / 0,498** | **−50,2 %** |
| malý náhled 1080p (10 fps) | 0,741 / 0,741 | 0,202 + 0,042 / 0,202 + 0,042 | **0,244 / 0,244** | **−67,1 %** |

CPU (% jádra, aplikace + pomocný proces; podíl P-jader v závorce), odhad energie CPU (mW, aplikace + pomocný proces):

| Scénář | CPU Off | CPU Automatic | energie Off | energie Automatic |
|---|---|---|---|---|
| bez okna kamery | 0,1 / 0,1 (14 / 7 %) | 0,1 / 0,1 (13 / 4 %) | 0,1 / 0,1 | 0,2 / 0,2 |
| normální okno 720p | 18,1 / 18,7 (9 %) | 13,4 + 4,5 / 13,7 + 4,4 (7 %) | 53 / 51 | 28 + 7 / 29 + 7 (−32 %) |
| malý náhled 720p | 12,3 / 12,6 (7–8 %) | 7,5 + 4,4 / 7,7 + 4,5 (6–7 %) | 38 / 38 | 17 + 7 / 17 + 7 (−37 %) |
| normální okno 1080p | 36,3 / 37,5 (17–20 %) | 27,3 + 4,6 / 27,0 + 4,5 (9–10 %) | 138 / 133 | 66 + 7 / 68 + 8 (−45 %) |
| malý náhled 1080p | 23,0 / 22,6 (10–11 %) | 9,1 + 4,6 / 9,8 + 4,7 (7–8 %) | 80 / 82 | 27 + 8 / 25 + 7 (−59 %) |

Paměť (`phys_footprint`, MB, obě kola shodně ±0,2 MB):

| Scénář | Off aplikace | Automatic aplikace | `VTDecoderXPCService` | součet Automatic | navíc |
|---|---|---|---|---|---|
| bez okna kamery | 26,2 | 26,2 | – (žádný proces) | 26,2 | 0 |
| normální okno 720p | 98,0 | 93,4 | 17,4 | 110,8 | **+12,7** |
| malý náhled 720p | 70,5 | 65,9 | 17,4 | 83,3 | **+12,7** |
| normální okno 1080p | 145,0 | 133,9 | 32,8 | 166,7 | **+21,7** |
| malý náhled 1080p | 80,6 | 69,1 | 32,9 | 102,0 | **+21,3** |

Snímky/s (pomocný program, produktový dekodér, 30 s po 5 s zahřátí, simulátor; 2 kola):

| Scénář | Off: dekódováno / převedeno | Automatic: dekódováno / převedeno |
|---|---|---|
| okno 720p (1280 × 720) | 25,03 / 25,03 | 25,00 / 25,00 |
| malý náhled 720p (640 × 360) | 25,03 / 8,37 | 25,00–25,03 / 8,33–8,37 |
| okno 1080p (1920 × 1080) | 25,00 / 25,00 | 25,00 / 25,00 |
| malý náhled 1080p (640 × 360) | 25,00 / 8,33 | 25,00 / 8,33 |

Malý náhled převádí jen splatné snímky: pomocný program žádá další snímek 100 ms po posledním převedeném, proto 8,3 místo
10 za sekundu (hub aplikace plánuje po 100 ms od termínu). V aplikaci (AOT) to dokládá pomocný proces: 1,5 M instr. na
snímek (720p) a 1,7 M (1080p) v okně i v malém náhledu, tj. 25 dekódovaných snímků/s v obou režimech, a instrukce
malého náhledu o třetinu pod oknem.

- **Úspora instrukcí** 50–51 % v normálním okně a 58 % / 67 % v malém náhledu (mez ≥ 40 %; T-192: −48 až −63 %).
  Aplikace v AOT dělá méně práce než Debug JIT v T-192 (SW okno 720p 0,37 proti 0,41–0,45 G/s), poměr úspory je stejný.
- **Doba CPU** (aplikace + pomocný proces) s VT není vyšší: 720p 18,0 proti 18,4 %, malý náhled 12,0 proti 12,5 %,
  1080p 31,7 proti 36,9 %, malý náhled 1080p 14,1 proti 22,8 %. Pomocný proces stojí ~4,5 % jádra při malém počtu
  instrukcí (čeká na hardware), jako v T-192.
- **Paměť navíc** +12,7 MB (720p) a +21,5 MB (1080p) na stream, mez 40 MB platí. Pomocný proces 17,4 / 32,8 MB,
  aplikace o 4,6 / 11 MB méně (bez softwarového poolu snímků).
- **Bez okna kamery** se zařízení VT nevytvoří a `VTDecoderXPCService` aplikace nevznikne (0 procesů, žádný řádek
  „Camera video decoding“). Při jen sledování aplikace ke kameře vůbec není připojená, cesta je pro obě volby stejná.
  Instrukce samotného sledování jsou malé (0,5–1 M instr./s) a mezi procesy se liší víc než mezi volbami: 30 s (2 páry)
  Off 1,01 / 1,12, Automatic 1,10 / 1,01 M/s (−0,9 %); 120 s (6 párů, pořadí ABBA) Off 0,65–0,76, Automatic 0,71–0,95
  (+14,8 %); 300 s po 10 s úsecích (2 páry) Off 0,90 / 0,55, Automatic 0,53 / 0,60 (−22 %). Znaménko rozdílu se mezi
  sériemi mění a rozptyl téže volby je až ±30 %, takže mez ±5 % tu měřením rozlišit nejde. Ustálená hladina po prvních
  ~20 s (medián 10s úseků) je u obou voleb stejná: Off 0,49, Automatic 0,49 / 0,55 M/s; vyšší běhy mají jednotlivé
  delší úseky okolo 1 M/s bez vazby na volbu. Rozhoduje proto detekce bez okna níže (skutečná práce s kamerou): +0,6 %.

### Detekce bez okna, dvě kamery, zavření a znovuotevření okna (Release AOT)

| Kontrola | Off | Automatic | Výsledek |
|---|---|---|---|
| detekce chyb tisku bez okna (scénář `printing`, detekce zapnutá, vzorek každé 2 s, 2 kola) | 15,51 / 15,42 M instr./s, 29,3 MB | 15,78 / 15,32 M instr./s, 29,3 MB | **+0,6 %**, 0 procesů `VTDecoderXPCService`, žádné plné dekódování |
| dvě kamery (720p + 1080p, dvě okna, 2 kola) | 1,246 / 1,242 G/s, 45,0 / 48,0 % CPU, 177,8 / 175,0 MB | 0,476 + 0,079 / 0,477 + 0,079 G/s, 34,3 + 8,5 / 35,5 + 8,5 % CPU, 160,8 + 46,9 / 158,9 + 46,9 MB | **−55,4 %** instrukcí, paměť **+30,4 MB** za dva streamy; jeden pomocný proces pro obě relace (46,9 MB ≈ 17,4 + 32,8 − 3,3) |
| zavření okna (tiskárna offline → T-151 okno zavře po 30 s) | – | pomocný proces 17,4 MB → **3,3 MB** po 10 s lhůtě hubu (relace uvolněná); proces zůstává, systém ho drží pro další relaci | splněno („skončí nebo jeho paměť klesne“) |
| znovuotevření (tiskárna zase online → okno se otevře po 10 s) | – | nové spojení, „Camera video decoding: videotoolbox“, pomocný proces znovu 17,3 MB | splněno |

Aplikace s dvěma okny drží jen jeden `VTDecoderXPCService`; jeho paměť roste s počtem relací (17,4 MB za relaci 720p,
32,8 MB za 1080p, 3,3 MB základ).

### Kvalita obrazu

Pomocný program dekódoval týž klip (`file://`) jednou softwarově a jednou přes VideoToolbox a porovnal snímky 0
(klíčový), 37, 149 a 500 v plném rozlišení (720p a 1080p, `BgraConverter` bez zmenšení) i zmenšené na 640 × 360
(dvouprůchodové zmenšení malého náhledu). **Průměrná absolutní odchylka 0,000 ve všech kanálech, největší odchylka 0,
průměrná znaménková odchylka 0** – snímky jsou bit po bitu stejné. H.264 je bitově přesný standard (VideoToolbox vrací
stejné Y/Cb/Cr jako software) a swscale převádí NV12 stejně jako YUV 4:2:0 (plný rozsah, BT.709). Okem (snímek 149
z 1080p obou cest vedle sebe): stejné barvy, oranžové díly a tmavá podložka bez posunu barev. Mez ≤ 2 úrovně platí s rezervou.
Jak obraz vypadá v okně na obrazovce, je stejné pro obě cesty (dostává stejné BGRA); kontrola okem v okně → T-127.

### Zpoždění

Čas od paketu (položka `Packet` z `ReadAsync`, ještě před dekódováním) po převedený snímek (`Frame`), pomocný program,
simulátor, 30 s, 2 kola; ms medián / p95 / p99 / max:

| Scénář | Off | Automatic | rozdíl mediánu |
|---|---|---|---|
| okno 720p | 3,76–3,79 / 6,2–6,3 / 9,9–11,4 / 11,8–14,8 | 4,88–5,06 / 6,8–6,9 / 8,1–8,3 / 10,6–10,8 | +1,1 až +1,3 ms |
| malý náhled 720p | 4,16–4,23 / 6,9–7,2 / 8,7–10,9 / 10,0–13,0 | 5,46–5,63 / 7,5–7,7 / 8,4–8,5 / 8,7–10,6 | +1,3 až +1,4 ms |
| okno 1080p | 8,13–8,36 / 12,8–13,3 / 18,5–19,0 / 23,9–27,9 | 6,79–6,80 / 8,7–8,9 / 9,8–10,0 / 14,0–14,3 | −1,4 ms |
| malý náhled 1080p | 9,32–9,57 / 14,1–14,7 / 18,4–19,6 / 21,9–24,8 | 8,30–8,34 / 11,1–11,6 / 12,0–12,3 / 12,1–12,9 | −1,1 ms |

Žádný snímek navíc ve frontě (každý paket dá svůj snímek hned, `AV_CODEC_FLAG_LOW_DELAY`, rozdíl paketů a snímků 0).
VideoToolbox přidá u 720p ~1 ms, u 1080p je rychlejší a má menší rozptyl. Mez „zhoršení o víc než jeden snímek (40 ms)“
je daleko.

### Přepnutí volby za běhu, robustnost

- **Přepnutí za běhu** (pomocný program, simulátor 720p, Automatic → Off v 10 s → Automatic ve 20 s): 253 / 250 / 251
  snímků, největší mezera 45 / 55 / 63 ms, řádky logu `videotoolbox` → `software (turned off in the settings)` →
  `videotoolbox`. **Nalezená chyba (opraveno v T-205):** simulátor posílal u klipu MP4 SPS a PPS jen před prvním IDR
  snímkem smyčky (MP4 je má jen v `avcC`), ačkoli `docs/simulator.md` slibuje „jako Buddy3D před každým IDR“. Dekodér, který
  přepnutí otevře na dalším klíčovém snímku, pak neměl parametry a okno stálo až do konce smyčky klipu (14 s a 24 s
  bez snímku). `H264Clip` teď dává SPS a PPS před každý IDR snímek (poslední předchozí v pořadí dekódování); testy
  `RtspCameraTests.EveryIdrFrameGetsTheParameterSetsWhenTheClipHasThemOnlyOnce`, `…AnIdrFrameGetsTheLatestParameterSetsBeforeIt`
  a `HardwareDecodingDeviceTests.AChangedSettingKeepsTheSimulatedCameraRunningWhenItsClipHasTheParameterSetsOnlyOnce`
  (bez opravy 50 ze 71 snímků). Skutečná Buddy3D posílá SPS a PPS před každým IDR (fixture `buddy3d.h264`,
  `docs/timelapse-spike.md`) a navíc `sprop-parameter-sets` v SDP (T-014), takže produkt se jí to netýká.
  Pojistka pro jiné kamery (T-207): dekodér si u proudu bez SPS / PPS v SDP pamatuje poslední SPS a PPS z paketů
  a dá je novému kontextu kodeku jako extradata (testy `ParameterSetsOnceTests`, simulátor s
  `H264Clip.Parse(…, repeatParameterSets: false)`).
- **Hardened runtime:** VideoToolbox v podepsaném AOT bundlu funguje bez nového entitlementu (log `videotoolbox`,
  pomocný proces vznikl, žádné varování).
- **Zamčená obrazovka:** všechna měření běžela při zamčené obrazovce; dekódování VT běží (25 snímků/s, pomocný proces).
- **Uspání a probuzení Macu** (`kVTInvalidSessionErr`) a pohled na okno kamery okem agent udělat nemůže (vzdálené
  sezení, Mac by se sám neprobudil) → T-127. Automaticky je návrat k softwaru po chybě dekódování pokryt testy T-203
  (`AFailureWhileDecodingContinuesInSoftwareFromTheNextKeyFrame` a další).

## Výsledky implementace (T-206)

Stav 2026-11-15 (core-dev, Windows 11 Pro 10.0.26300, AMD Ryzen 7 3800X 8 jader / 16 vláken, NVIDIA GeForce RTX 4060
s ovladačem 32.0.16.1742 jako jediná GPU pro vykreslování, .NET SDK 11.0.100). Rychlé orientační měření podle zadání
T-206 (jedna GPU, normální okno 720p, cykly a CPU proti `Off`); plné měření podle oddílu „Windows – měření pro přepnutí
výchozího stavu“ je v T-125 (2ah).

### Co FFmpeg na Windows dělá

- **Build (T-202):** hwaccel `h264_d3d11va` (staré API) a `h264_d3d11va2` (hwcontext `d3d11va`, `AV_PIX_FMT_D3D11`,
  ten používá `FFmpegDecoder`), žádný jiný hwaccel, LGPL 3 (test `FFmpegWindowsBuildTests`). DLL `d3d11.dll` /
  `dxgi.dll` načítá FFmpeg až za běhu.
- **Zařízení:** `av_hwdevice_ctx_create` bez názvu = výchozí adaptér (`D3D_DRIVER_TYPE_HARDWARE`). Na tomto PC je vedle
  RTX 4060 i „Microsoft Remote Display Adapter“ (vzdálená plocha); dekóduje RTX 4060 (čítač „Video Decode“ 3 %).
- **Mapování:** `hwcontext_d3d11va.c` (FFmpeg 9.0) nemá `map_from`, takže `av_hwframe_map` snímku D3D11 vždy vrátí
  ENOSYS. Textury dekodéru mají jen `D3D11_BIND_DECODER` a procesor je číst nemůže; každá cesta k pixelům jde přes
  staging texturu FFmpeg (`CopySubresourceRegion` + `Map(D3D11_MAP_READ)`, čeká na GPU). **„map proti transfer“ se tak
  měřit nedá**; `HardwareDecoderSelection.MapsFrames(D3D11VA)` = `false` a kopie jde rovnou, bez pokusu o mapování.
  Test `HardwareDecodingD3D11VATests.FFmpegCannotMapD3D11Frames` selže, až to nová verze FFmpeg umět bude.
- **Kopie bez alokace na snímek:** `av_hwframe_transfer_data` do prázdného snímku alokuje pro každý snímek nový nativní
  obraz (`transfer_data_alloc`). Dekodér proto kopíruje do jednoho `AVFrame` (NV12, formát `sw_format` kontextu snímků)
  alokovaného při první kopii relace a uvolněného s ní; barevný rozsah a matici přenese ručně (`av_frame_copy_props` by
  na opakovaně použitý snímek přidávalo vedlejší data). Platí i pro záložní kopii VideoToolboxu na Macu
  (`vt_transfer_data_from` si na snímek alokuje jen malý pomocný snímek mapování, ne obraz).
- **Ztráta zařízení:** chyby `end_frame` hwaccel (`DecoderBeginFrame` / `SubmitDecoderBuffers` po odebrání zařízení)
  dekodér H.264 bez `AV_EF_EXPLODE` jen zapíše a snímek vydá dál; spolehlivě se ztráta projeví až při kopii: `Map` staging
  textury vrátí `DXGI_ERROR_DEVICE_REMOVED` → `AVERROR_UNKNOWN` → obecný návrat k softwaru T-203 (jeden `Warning`
  „… failed while copying a frame“, software od dalšího klíčového snímku). Protože se kopíruje každý převedený snímek,
  pozná se to hned u dalšího snímku okna (malý náhled do ~120 ms). Simulováno testem
  `HardwareDecodingDeviceTests.ADeviceLostWhileCopyingContinuesInSoftwareFromTheNextKeyFrame`; skutečný
  `Win+Ctrl+Shift+B` → T-125.
- **VM bez GPU (Microsoft Basic Render Driver) – očekávané, neověřené (→ T-125, 2ah):** podle zdrojů FFmpeg zařízení
  D3D11 vznikne, ale nemá dekodér H.264; hwaccel se neinicializuje a FFmpeg zvolí softwarový formát → „failed while
  starting“ a software (cesta T-203). Testy `[HardwareDecodingFact]` by se tam měly přeskočit: sonda testů dekóduje první klíčový snímek fixture a vyžaduje snímek
  `AV_PIX_FMT_D3D11`.

### Postup orientačního měření

- Měřicí program mimo repozitář (dočasný, ve scratchpadu, smazaný): veřejné API `FFmpegCameraFeedFactory` (Debug,
  `UseTestHardwareDecoder("d3d11va")` = cesta `LAYERPEEK_TEST_HW_DECODER`, resp. `HardwareDecoding = Off`) a
  `CameraStreamDemand` jako okno kamery, **bez Avalonie** (vykreslení je v obou variantách stejné a ostatní agenti
  používali plochu, okno aplikace se proto neotevíralo). Knihovna v Debug (JIT); práci dělá nativní FFmpeg.
- Simulátor (`tools/PrusaSimulator`, `idle`, `--fps 25`, port 18566) s vestavěným klipem Buddy3D 1280 × 720
  (Constrained Baseline, skutečná nahrávka kamery), RTSP přes loopback.
- Scénáře: **normální okno 720p** při 100 % DPI = `DisplaySize` 1280 × 720 (obraz v plném rozlišení, převod BGRA každého
  snímku), **malý náhled** = `DisplaySize` 320 × 180, další převod 100 ms po předchozím (vyšlo 8,3 převodu/s), **bez
  okna** = jen pakety (pro srovnání). 15 s zahřátí, 30 s měření, 2 kola se střídaným pořadím.
- Metriky: `QueryProcessCycleTime` (cykly procesu včetně uživatelské části ovladače GPU), `TotalProcessorTime`
  (v % jednoho jádra), private bytes a working set na konci měření, čítače `\GPU Engine(pid_<pid>_*engtype_VideoDecode)`,
  `…engtype_3D`, `\GPU Process Memory(pid_<pid>_*)\Dedicated Usage` a `Shared Usage` (průměr vzorků po 1 s).
- Počítač nebyl v klidu: souběžně běžely další agenti (buildy, testy), proto 2 kola; rozptyl kol je malý.

### Výsledky (kolo 1 / kolo 2)

| Scénář | Volba | Gcyklů/s | CPU (% jádra) | private MB | working set MB | GPU Video Decode | GPU dedik. / sdíl. MB |
|---|---|---|---|---|---|---|---|
| okno 720p | Off | **0,205 / 0,205** | 5,2 / 5,4 | 29,7 / 29,6 | 52,8 / 52,7 | – | – |
| okno 720p | D3D11VA | **0,545 / 0,531** | 12,0 / 13,7 | 131,1 / 130,5 | 93,2 / 93,3 | 3,1 / 2,7 % | 39 / 11 |
| malý náhled | Off | **0,198 / 0,183** | 4,1 / 4,0 | 26,7 / 27,5 | 49,8 / 50,8 | – | – |
| malý náhled | D3D11VA | **0,214 / 0,216** | 4,4 / 4,9 | 134,2 / 133,1 | 96,9 / 96,0 | 3,2 / 3,0 % | 39 / 17 |
| bez okna | (jen pakety) | 0,071 / 0,060 | 1,5 / 1,6 | 21,0 / 21,9 | 43,3 / 43,3 | – | – |

Doba dekódování (lokální soubor 30× klip Buddy3D přehrávaný co nejrychleji, po 100 snímcích zahřátí, 2 030 snímků,
kolo 1 / kolo 2):

| Převod | Off: ms/snímek (zeď / CPU) | D3D11VA: ms/snímek (zeď / CPU) |
|---|---|---|
| 1280 × 720 (okno) | 1,15 / 1,16 · 1,25 / 1,26 | 2,50 / 2,80 · 2,49 / 2,70 |
| 320 × 180 (náhled) | 1,09 / 1,12 · 1,11 / 1,12 | 1,40 / 1,58 · 1,35 / 1,54 |

**Závěr pro tento počítač:** D3D11VA mez návrhu nesplňuje. V okně kamery 720p **+160 % cyklů** a 2,4× doba CPU,
v malém náhledu +8 až +18 % cyklů; paměť procesu **+~100 MB** private bytes (+40 MB working set; uživatelská část
ovladače NVIDIA a pool povrchů dekodéru), mez je ≤ 50 MB. Samotné dekódování ve hardwaru je levné (malý náhled, který
kopíruje 8 snímků/s, je skoro stejný jako software), drahá je **kopie z GPU** přes staging texturu (~1,3 ms CPU na snímek
720p, čekání na GPU a čtení přes PCIe). Software na Ryzenu dekóduje 720p Baseline za ~1 ms. Na integrované GPU (sdílená
paměť) a na slabším procesoru může vyjít jinak → T-125; bez lepšího výsledku jinde zůstává software (rozhoduje uživatel).
Zlepšit kopii by šlo jen vlastním D3D11 interop (sdílená textura do rendereru bez kopie do procesoru), což T-206
vylučuje (žádný Direct3D interop v C#).

## Linux – měření a podklad pro VA-API (T-263)

Změřeno 2026-11-29 na vývojovém stroji M5 (CachyOS, jádro 7.3, glibc 2.44, KDE Plasma 6 na Waylandu), AMD Ryzen 7 PRO
7840U (8 jader / 16 vláken, governor `performance`, napájení ze sítě) s integrovanou Radeon 780M (Mesa 26.3.1, radeonsi,
libva 2.24). Rozhodnutí uživatele 2026-11-28: na Linuxu zatím jen software, o VA-API se rozhodne po tomto měření.

### Postup

- **Aplikace:** Debug build (JIT; Native AOT na Linuxu je až T-255, práci dělá stejně nativní FFmpeg), knihovny FFmpeg
  z `build/linux/build-ffmpeg.sh` (T-256, software, `thread_count = 1`). Izolovaný testovací režim
  (`LAYERPEEK_TEST_DATA_DIR` ve scratchpadu, přípona instance), profil uživatele netknutý. Okna kamery se otevírala
  položkou „Show camera“ v menu ikony přes DBusMenu, režim okna (normální / malý náhled) z `camera-windows.json`.
- **Simulátor:** dvě instance `tools/PrusaSimulator` (`idle`, `--fps 25`), každá se svou kamerou: klip 1280 × 720
  (1,04 Mb/s) a 1920 × 1080 (2,36 Mb/s), oba přepočtené libx264 z vestavěného klipu Buddy3D (Constrained Baseline, GOP 50,
  `yuvj420p`, BT.709). Klipy s ~1080p ze skutečné nahrávky (`coreone-…-60s.mp4` z T-192) na tomto stroji nejsou;
  přepočtený klip má jemnější obraz než skutečná kamera, dekodér je tak spíš víc zatížený.
- **Scénáře:** bez okna (jen sledování), normální okno 960 × 540 (škálování 1,0, převod na 960 × 540 BGRA každého
  snímku), malý náhled 320 × 180 (převádí jen splatné snímky), dvě okna (720p + 1080p). 15 s zahřátí, 30 s měření,
  2 kola se střídaným pořadím. Že dekodérů běží tolik, kolik je oken, se kontrolovalo podle řádků „Camera video
  decoding: software …“ v logu.
- **Metriky:** CPU v % jednoho jádra (`utime + stime` z `/proc/<pid>/stat`), paměť na konci měření ze
  `/proc/<pid>/smaps_rollup` (RSS, private = `Private_Clean + Private_Dirty`), pro srovnání CPU kompozitoru
  (`kwin_wayland`). Čítače instrukcí ani cyklů (`perf`) na stroji nejsou; CPU % je při pevném governoru a napájení ze
  sítě mezi koly stabilní (rozdíl ≤ 1 bod, u dvou oken 4 body).
- **Zátěž:** load average před během 1,5–3,3; ve 2. kole běžel u 4 scénářů souběžně cizí build (load 34–60), výsledky
  se od 1. kola liší o ≤ 1 bod.

### Výsledky – aplikace, software (kolo 1 / kolo 2)

| Scénář | CPU aplikace (% jádra) | CPU kwin_wayland | RSS MB | private MB |
|---|---|---|---|---|
| bez okna (jen sledování) | 0,4 / 0,4 | 6,7 / 7,6 | 187 / 187 | 82 / 82 |
| normální okno 720p | **11,9 / 10,9** | 9,1 / 8,4 | 271 / 265 | 147 / 142 |
| malý náhled 720p | **8,1 / 7,5** | 7,6 / 9,1 | 254 / 264 | 131 / 142 |
| normální okno 1080p | **16,9 / 17,7** | 9,6 / 10,1 | 277 / 278 | 155 / 156 |
| malý náhled 1080p | **12,0 / 12,2** | 8,2 / 9,2 | 269 / 269 | 147 / 146 |
| dvě okna (720p + 1080p) | **31,7 / 27,9** | 8,7 / 7,7 | 294 / 292 | 176 / 175 |
| dva malé náhledy (720p + 1080p) | **17,4 / 17,3** | 9,8 / 8,1 | 280 / 283 | 163 / 165 |

- První okno přidá ~60–75 MB private (vykreslování Avalonie, buffery FFmpeg, převodník), každé další ~20–30 MB.
- Kompozitor má i bez okna kamery 6–8 % (plocha uživatele); okno kamery mu přidá 1–3 body.

### Orientační srovnání se VA-API (systémový FFmpeg)

Build T-256 VA-API nemá, proto orientačně systémovým `ffmpeg` 9.1 (Arch, `--enable-vaapi`) na stejných klipech:
1 vlákno dekodéru, tempo 25 snímků/s (`-re`), 20 s, CPU procesu z `getrusage`, 2 kola. Převod na 960 × 540 BGRA
(`scale` + `format=bgra`, swscale bilinear) odpovídá normálnímu oknu aplikace.

| Varianta | 720p: CPU % · max. RSS MB | 1080p: CPU % · max. RSS MB |
|---|---|---|
| software, jen dekódování | 4,1 / 4,0 · 67 | 9,7 / 7,8 · 74 |
| software + převod BGRA (≈ okno) | **11,3 / 11,6** · 76 | **16,5 / 17,3** · 83 |
| VA-API + kopie z GPU (NV12), bez převodu | 3,1 / 3,3 · 112 | 5,4 / 5,5 · 115 |
| VA-API + kopie z GPU + převod BGRA (≈ okno) | **11,7 / 11,3** · 121 | **16,4 / 15,7** · 124 |
| VA-API, snímek zůstane v GPU (spodní mez) | 1,6 / 1,6 · 105 | 2,6 / 1,8 · 108 |
| VA-API + zmenšení v GPU (`scale_vaapi`) + kopie + převod | 15,7 / 10,7 · 123 | 12,0 / 11,7 · 120 |

- **Normální okno:** VA-API neušetří nic (720p ±0, 1080p −0,1 až −1,6 bodu). Samotné dekódování je na tomto procesoru
  levné (720p 4 %, 1080p 8–10 % jádra); drahý je převod na BGRA a u VA-API navíc čtení snímku z paměti GPU (na APU
  nekešovaná sdílená paměť), které úsporu dekódování sní.
- **Malý náhled:** převádí se jen pár snímků za sekundu, dekóduje se každý. Odhad podle řádků výše: −3 body (720p)
  a −6 až −8 bodů (1080p) na kameru, tj. −35 až −55 % CPU náhledu; jediný scénář, kde by VA-API pomohlo.
- **Paměť:** +40–50 MB na proces (uživatelská část ovladače Mesa, libva, pool povrchů dekodéru); mez návrhu (T-192) je
  ≤ 40 MB na stream.
- **Zmenšení v GPU** by potřebovalo `libavfilter` (build T-256 ho vypíná) a vlastní cestu snímku; výsledek je
  nestabilní a nijak výrazně lepší.
- Čísla jsou z jiného buildu (systémový FFmpeg 9.1, gcc, jiné volby), proto jen orientačně; měřit by se muselo znovu
  s buildem T-256 + `--enable-vaapi` a v aplikaci (`av_hwframe_map` místo kopie, T-203).

### Co by VA-API znamenalo (podklad pro rozhodnutí)

- **Licence:** libva (MIT), ovladače Mesa (MIT), Intel `intel-media-driver` (MIT / BSD-3-Clause), `nvidia-vaapi-driver`
  (MIT). FFmpeg s `--enable-vaapi` zůstává LGPL 3 (VA-API není `--enable-gpl` ani `--enable-nonfree`). Licenčně v pořádku.
- **Build a závislosti:** `--enable-vaapi` (+ `vaapi_drm`; `vaapi_x11` vypnout) potřebuje při buildu hlavičky libva
  (`libva-dev` v kontejneru Ubuntu 24.04) a **`libavutil.so` pak má `NEEDED libva.so.2` a `libva-drm.so.2`** – FFmpeg
  libva nenačítá dynamicky (`dlopen`), na rozdíl od NVDEC (`ffnvcodec`). Porušuje to zásadu T-202 / T-256 „bez externích
  knihoven, jen glibc“ (kontrola NEEDED v `build-ffmpeg.sh`) a **bez libva v systému by nešla načíst ani softwarová
  kamera**. Možnosti:
  1. libva přibalit do AppImage (T-266, ~250 kB, MIT). Riziko: libva hledá ovladače ve složce zakompilované při buildu
     (Ubuntu/Debian `/usr/lib/x86_64-linux-gnu/dri`, Arch `/usr/lib/dri`, Fedora `/usr/lib64/dri`), takže aplikace by
     musela nastavit `LIBVA_DRIVERS_PATH` se seznamem složek; a přibalená libva musí být **novější** než ovladače
     systému (ovladač exportuje `__vaDriverInit_1_<verze>` a libva hledá jen od své verze dolů) – tedy libva vlastním
     buildem z nejnovějších zdrojů, ne z Ubuntu 24.04 (libva 2.20 by ovladače rolling distribucí nenačetla).
  2. libva ze systému jako požadovaná závislost AppImage (balíček `libva2` / `libva`) – jednodušší, ale bez ní kamera
     nefunguje vůbec; na čistých instalacích ověřit (M1–M5).
  3. Druhá sada knihoven FFmpeg s VA-API vedle softwarové, načtená jen při úspěšném `dlopen("libva.so.2")` – bez rizika
     pro software, ale dvojnásobná velikost a složitější načítání (`FFmpegRuntime`).
- **Ovladače na distribucích matice T-270:**

  | GPU | M1/M2/M3 Ubuntu | M4 Debian 13 | M5 Arch / CachyOS |
  |---|---|---|---|
  | AMD (radeonsi) | `mesa-va-drivers`, H.264 ano | `mesa-va-drivers` (main), H.264 ano | v balíčku `mesa`, H.264 ano (ověřeno zde: `vainfo` hlásí H.264 CB/Main/High VLD) |
  | Intel (Gen 8+) | `intel-media-va-driver` (iHD; ve výchozí instalaci ověřit), starší `i965-va-driver` | `intel-media-va-driver` (main; `-non-free` jen pro kódování) | `intel-media-driver` doinstalovat |
  | NVIDIA (proprietární) | jen komunitní `nvidia-vaapi-driver` (NVDEC, universe; potřebuje `nvidia-drm.modeset=1`, laděný hlavně pro Firefox) | `nvidia-vaapi-driver` (contrib) | `libva-nvidia-driver` |
  | NVIDIA (nouveau), VM | ne / jen velmi staré GPU; VM bez GPU nic (zůstane software) | stejně | stejně |

  Názvy balíčků a složek jsou z dokumentace distribucí, na M1–M4 neověřené; ověřeno jen M5 s AMD.
  Mimo matici: Fedora a openSUSE dodávají Mesa bez H.264 VA-API (patenty; Fedora jen `mesa-freeworld` z RPM Fusion).
  Návrat k softwaru T-203 by tyto případy pokryl (zařízení nevznikne / hwaccel se neinicializuje → software).
- **Bezpečnost (T-050):** data řezů z nedůvěryhodné kamery by zpracoval i ovladač GPU v procesu aplikace (Mesa / iHD
  běží v uživatelském prostoru procesu, na rozdíl od `VTDecoderXPCService` na macOS).
- **Odhad práce (bez rozhodnutí o variantě 1–3):** build a balení 1,5–3 dny (libva v kontejneru nebo vlastní build,
  úprava kontroly NEEDED a licencí, `LIBVA_DRIVERS_PATH`, AppImage T-266), Camera.FFmpeg 0,5–1 den (`AV_HWDEVICE_TYPE_VAAPI`
  na render node `/dev/dri/renderD128`, mapování vs. kopie jako T-206, přepínač `vaapi`, testy jako
  `HardwareDecodingDeviceTests`), měření a ověření na M1–M5 s Intel / AMD / NVIDIA 1–2 dny. Celkem ~3–6 dní plus ruční
  ověření na hardwaru, který tu není (Intel, NVIDIA).
- **Rozhodnutí uživatele 2026-11-29 (T-263, otázka 2): VA-API se neimplementuje, „Automaticky“ na Linuxu = software**
  (doporučení agenta). Na tomto stroji VA-API
  v okně kamery nic neušetří (jako D3D11VA na Windows v T-206), malý náhled by ušetřil 3–8 bodů jádra na kameru za cenu
  +40–50 MB paměti, nové systémové závislosti, která ohrozí i softwarovou cestu, a 3–6 dní práce. Znovu otevřít,
  pokud uživatelé se slabým procesorem (např. Raspberry Pi / ARM, starší Intel) hlásí vysoké zatížení – pak nejdřív
  změřit na takovém stroji a zvážit variantu 3.
