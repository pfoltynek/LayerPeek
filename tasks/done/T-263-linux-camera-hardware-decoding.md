---
id: T-263
title: Linux – hardwarové dekódování kamery – měření softwaru a podklad pro rozhodnutí o VA-API
status: done
owner: core-dev
priority: P3
platform: linux
depends_on: [T-262]
---

> **Rozhodnutí uživatele 2026-11-28 (T-263 otázka 1):** na Linuxu zatím jen softwarové dekódování („Automaticky“ =
> software); o VA-API se rozhodne až po měření. Úkol zůstává průzkumem (P3); implementace VA-API by byla nový úkol po
> rozhodnutí uživatele.

## Cíl
Rozhodnout, zda volba „Hardwarové dekódování: Automaticky“ (T-203, T-204) na Linuxu znamená software, nebo VA-API.
Dnes `HardwareDecoderSelection.Select` rozlišuje jen macOS (VideoToolbox) a „jinde“ (software, Windows čeká na měření
T-125 / D3D11VA T-206) – Linux tedy dekóduje softwarově.

## Rozsah
- Změřit na Linuxu (simulátor + skutečná kamera tiskárny, rozlišení 1080p a více oken) CPU a paměť softwarového dekódování
  stejnou metodikou jako T-205 (macOS) / T-206 (Windows).
- Podklad pro rozhodnutí o VA-API (bez implementace): co by znamenalo `--enable-vaapi` v buildu T-262 (dynamické
  načítání `libva` – licence MIT, dopad na zásadu „bez externích knihoven“ z T-202), podpora ovladačů (Intel/AMD, NVIDIA
  přes `nvidia-vaapi-driver`) na distribucích matice z T-270, odhad práce. Doporučení architekta/agenta do poznámek.
- `HardwareDecoderSelection`: pokrýt testem, že Linux při „Automaticky“ dekóduje softwarově (dnes větev „jinde“);
  případné rozlišení OS výčtem místo `bool isMacOS` jen pokud to test vyžaduje.

## Akceptační kritéria
- [x] Měření softwarového dekódování na Linuxu zapsané v poznámkách (CPU %, paměť, počet oken) – simulátor 720p / 1080p,
      0 / 1 / 2 okna; se skutečnou kamerou tiskárny (na tomto stroji žádná) → přesunuto do T-270
- [x] Podklad pro rozhodnutí o VA-API (licence, ovladače, odhad) v poznámkách; nová otázka pro uživatele zapsaná do
      oddílu otevřených otázek a předaná v závěrečné zprávě
- [x] Test: na Linuxu „Automaticky“ = software
- [x] `docs/architecture.md` oddíl „Hardwarové dekódování kamery“ doplněn o Linux
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (rozhodnuto 2026-11-28: zatím jen software)
- **Otázka 2 (2026-11-29): VA-API na Linuxu ano / ne? Rozhodnutí uživatele 2026-11-29: ne, jen software.** Podklad: `docs/hw-decoding.md`, oddíl „Linux – měření
  a podklad pro VA-API (T-263)“. Doporučení agenta: ne, „Automaticky“ na Linuxu zůstává software (v okně kamery VA-API
  na měřeném stroji nic neušetří, malý náhled −3 až −8 bodů jádra na kameru; +40–50 MB paměti, nová systémová
  závislost `libva`, bez níž by nešla ani softwarová kamera, ~3–6 dní práce). Pokud ano: nový úkol s volbou varianty
  balení (přibalená vlastní libva / libva ze systému / druhá sada knihoven FFmpeg).

## Poznámky k implementaci
Hotovo 2026-11-29 na M5 (CachyOS, jádro 7.3, KDE Plasma 6 Wayland; AMD Ryzen 7 PRO 7840U, Radeon 780M, Mesa 26.3.1,
libva 2.24). Celé tabulky, postup a podklad: `docs/hw-decoding.md`, oddíl „Linux – měření a podklad pro VA-API (T-263)“;
krátce `docs/architecture.md` (oddíl „Hardwarové dekódování kamery“, bod Linux).

**Měření (aplikace Debug v izolovaném testovacím režimu, FFmpeg T-262, dva simulátory 720p / 1080p, 25 fps, 15 s
zahřátí, 30 s měření, 2 kola; CPU v % jednoho jádra, paměť ze `smaps_rollup`)**

| Scénář | CPU aplikace | private MB | RSS MB |
|---|---|---|---|
| bez okna (jen sledování) | 0,4 / 0,4 % | 82 | 187 |
| okno 720p (960 × 540) | 11,9 / 10,9 % | 147 / 142 | 271 / 265 |
| malý náhled 720p | 8,1 / 7,5 % | 131 / 142 | 254 / 264 |
| okno 1080p | 16,9 / 17,7 % | 155 / 156 | 277 / 278 |
| malý náhled 1080p | 12,0 / 12,2 % | 147 / 146 | 269 |
| dvě okna (720p + 1080p) | 31,7 / 27,9 % | 176 / 175 | 294 / 292 |
| dva malé náhledy | 17,4 / 17,3 % | 163 / 165 | 280 / 283 |

- Samotné dekódování H.264 (systémový `ffmpeg`, 1 vlákno, 25 fps) je jen 4 % (720p) / 8–10 % (1080p); zbytek je převod
  na BGRA a vykreslení. Kompozitor `kwin_wayland` +1–3 body s oknem kamery.
- Při prvním běhu skript otevíral druhé okno příliš brzy po prvním (menu se právě přestavovalo) a měřil jen jedno okno;
  scénáře dvou oken jsem přeměřil s kontrolou počtu dekodérů podle logu (2 / 2).
- **VA-API orientačně (systémový FFmpeg 9.1):** okno s kopií z GPU a převodem stejně CPU jako software (720p 11,5 vs
  11,4 %, 1080p 16,0 vs 16,9 %), samotné dekódování bez kopie 1,6–2,6 %, paměť +40–50 MB. Úspora by byla jen v malém
  náhledu (odhad −3 / −6 až −8 bodů na kameru).

**Podklad pro VA-API (podrobně v `docs/hw-decoding.md`):** licence v pořádku (libva, Mesa, intel-media-driver,
nvidia-vaapi-driver MIT / BSD; FFmpeg zůstává LGPL 3). Hlavní překážka: `--enable-vaapi` dá `libavutil` závislost
`NEEDED libva.so.2` + `libva-drm.so.2` (FFmpeg libva nenačítá přes `dlopen`), což porušuje zásadu T-202 / T-262 „jen
glibc“ a bez libva by nešla ani softwarová kamera; přibalená libva musí být novější než ovladače systému a potřebuje
`LIBVA_DRIVERS_PATH` (složky ovladačů se mezi distribucemi liší). Ovladače: AMD Mesa všude (mimo Fedoru / openSUSE),
Intel `intel-media-driver` (na Archu doinstalovat), NVIDIA jen komunitní `nvidia-vaapi-driver`. Odhad ~3–6 dní plus
ověření na Intel / NVIDIA. Doporučení: zatím neimplementovat; uživatel 2026-11-29 rozhodl: ne, jen software (otázka 2 výše).

**Kód:** pravidlo beze změny (`Automatic` na Linuxu = větev „jinde“ = software; výčet OS místo `bool isMacOS` test
nepotřeboval). Komentáře `HardwareDecoderSelection` doplněné o Linux. Nový test
`HardwareDecodingLinuxTests.OnLinuxAutomaticAndOffDecodeInSoftware` (továrna aplikace bez švu: `Automatic` i `Off`
dekódují celou fixture, žádné zařízení, log „software (not used on this OS yet)“ / „(turned off in the settings)“,
`AutomaticUsesHardware` = false) a `vaapi` mezi neznámými hodnotami testovacího přepínače
(`HardwareDecodingRuleTests`). Nový balíček žádný.

**Přesunuto do T-270:** měření se skutečnou kamerou tiskárny (na vývojovém stroji žádná není) a CPU / `vainfo` na stroji
s Intel nebo NVIDIA GPU a se slabším procesorem.

**Měřicí nástroje** (skript, klipy, srovnání systémovým FFmpeg) zůstaly ve scratchpadu, do repozitáře jen dokumentace,
test a komentáře.
