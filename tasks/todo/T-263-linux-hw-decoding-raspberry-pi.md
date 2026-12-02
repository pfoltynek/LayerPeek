---
id: T-263
title: Linux – výkon kamery na Raspberry Pi 5 a hardwarové dekódování H.264 (VAAPI) jako druhý krok
status: todo
owner: core-dev
priority: P3
platform: linux
depends_on: [T-256]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Navazuje na T-192 (průzkum), T-203 (sdílený základ, VideoToolbox),
> T-204 (volba „Hardwarové dekódování“), T-206 (D3D11VA). `HardwareDecoderSelection` / `HardwareDecodingPolicy` dnes
> rozlišují jen macOS a „ostatní“.

> **Rozhodnutí uživatele 2026-11-29:** fáze 1 Linuxu (první vydání) má **jen softwarové dekódování**, bez závislosti na
> libva. VAAPI je **druhý krok tohoto úkolu**; po něm je výchozí hodnota „Automaticky“ s náhradou softwarem. Dekodér
> `h264_v4l2m2m` pro Pi 4 se nedělá. Měří se na Raspberry Pi 5 (uživatel ho nainstaluje a otestuje sám); pokud bude
> zátěž CPU problém, vznikne nový úkol. Raspberry Pi 4 je „best effort“ (netestuje se). V kroku 2 se libva (MIT)
> přibalí do AppImage a `.tar.gz`, balíčky deb / rpm / AUR ji deklarují jako závislost, Flatpak ji má z runtime; bez
> ovladače VAAPI aplikace dekóduje softwarově.

## Cíl
**Krok 1:** na Linuxu se kamera dekóduje softwarově (`HardwareDecodingPolicy` na Linuxu = software, volba
„Hardwarové dekódování“ na Linuxu zakázaná s vysvětlením – pravidlo T-260 pro nefunkční volby, rozhodnuto 2026-11-29) a na
Raspberry Pi 5 (nemá hardwarový dekodér H.264) je změřené, jak si softwarové dekódování vede, aby příručka mohla uvést
realistická doporučení (počet kamer, profil snímkové frekvence T-185 / T-249).
**Krok 2:** na Linuxu x64 s GPU Intel / AMD umí kamera dekódovat H.264 přes VAAPI, výchozí „Automaticky“ s tichou
náhradou softwarem (stejná pravidla jako na Windows / macOS).

## Rozsah
- **Build FFmpeg – krok 2 (T-256):** `--enable-vaapi --enable-hwaccel=h264_vaapi` vyžaduje při překladu hlavičky libva
  a za běhu `libva.so.2` (+ `libva-drm.so.2`; MIT). Bez libva by se `libavcodec` vůbec nenačetl, proto (rozhodnuto
  2026-11-29):
  - **AppImage a `.tar.gz`:** `libva.so.2` a `libva-drm.so.2` se **přibalí** vedle knihoven FFmpeg (sestavené v kontejneru
    Ubuntu 22.04 pro obě architektury, glibc ≤ 2.35, resolver a `RUNPATH=$ORIGIN` jako u FFmpeg, T-256); ovladače VAAPI
    (`*_drv_video.so`) se nepřibalují, libva je hledá v systému (`LIBVA_DRIVERS_PATH` / výchozí cesta distribuce) –
    ověřit, že přibalená libva najde ovladače na Debianu, Ubuntu i Fedoře;
  - **deb / rpm / AUR:** libva je **závislost balíčku** (Debian / Ubuntu `libva2`, `libva-drm2`; Fedora / openSUSE
    `libva` / `libva2`; Arch `libva`) a nepřibaluje se (T-267);
  - **Flatpak:** libva z runtime `org.freedesktop.Platform` (T-268);
  - **bez ovladače VAAPI / GPU** (nebo s chybou otevření zařízení) aplikace tiše dekóduje softwarově se záznamem do logu.
  - Licence: libva (MIT) do `ThirdPartyLicenses` a okna licencí pro kanály, které ji přibalují; řádek configure
    s `--enable-vaapi` do `BUILD.txt` a archivu zdroje (T-199).
  Test stejné sady funkcí (T-256) řádky `hwaccel` vynechává.
- **Výběr dekodéru:** `HardwareDecoderSelection` / `HardwareDecodingPolicy` rozšířit o Linux (`AV_HWDEVICE_TYPE_VAAPI`,
  render node `/dev/dri/renderD128`, ověření `FFmpegRuntime` „built && decoder“); chyba otevření zařízení = tichý
  přechod na software se záznamem do logu (jako D3D11VA). V kroku 1 Linux = vždy software; po kroku 2 výchozí hodnota
  „Automaticky“ (rozhodnuto 2026-11-29).
- **Raspberry Pi 4 – V4L2 M2M:** dekodér `h264_v4l2m2m` se **neimplementuje** (rozhodnuto 2026-11-29); Pi 4 zůstává
  u softwaru, neměří se a je „best effort“ (rozhodnuto 2026-11-29).
- **Měření – krok 1:** CPU a latence na **Raspberry Pi 5** (software, Raspberry Pi OS 64bit; měří uživatel na vlastním
  Pi 5, agent připraví postup a skript) pro 1 a 2 kamery a profily malého náhledu (T-249) – postup jako v T-205 /
  T-206, výsledky do `docs/hw-decoding.md`. Pokud je zátěž CPU pro běžné použití příliš vysoká, architect založí nový
  úkol (rozhodnuto 2026-11-29).
- **Měření – krok 2:** x64 s Intel iGPU (software vs. VAAPI) pro 1 a 2 kamery.
- **Flatpak (krok 2):** VAAPI v sandboxu přes `--device=dri` a ovladače z rozšíření GL runtime (T-268).

## Akceptační kritéria
Krok 1 (fáze 1, bez libva; zakázaná volba s vysvětlením potvrzena uživatelem 2026-11-29):
- [ ] Na Linuxu se dekóduje softwarově; volba „Hardwarové dekódování“ na Linuxu zakázaná s vysvětlením (test;
      nový text ve všech 8 jazycích); build FFmpeg ani balíčky nezávisí na libva (fork: fork: softwarově, „Automaticky“ = software (test); zakázání volby s vysvětlením chybí)
- [ ] Postup měření na Raspberry Pi 5 připravený, výsledky (od uživatele) v `docs/hw-decoding.md`, doporučení pro
      příručku předané do T-269; při vysoké zátěži založený nový úkol (ruční měření → přesunuto do T-270)

Krok 2 (VAAPI):
- [ ] VAAPI na x64 (Intel nebo AMD) dekóduje živý stream simulátoru i skutečné kamery; chyba zařízení = software
      s logem (test s falešným zařízením)
- [ ] Výchozí hodnota „Automaticky“ s náhradou softwarem; bez ovladače VAAPI / bez GPU kamera funguje softwarově (test
      s falešným zařízením, ruční běh ve VM bez GPU → T-270)
- [ ] AppImage a `.tar.gz` přibalují `libva.so.2` a `libva-drm.so.2` (kontrola obsahu a glibc ≤ 2.35, načtení jen ze
      složky aplikace); deb / rpm / AUR deklarují libva jako závislost (předáno do T-267); licence libva v
      `ThirdPartyLicenses`
- [ ] Měření x64 (software vs. VAAPI) v `docs/hw-decoding.md`

Obojí:
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Závislost na libva~~ → fáze 1 jen softwarové dekódování, bez závislosti na libva; VAAPI jako druhý krok tohoto
   úkolu (rozhodnuto 2026-11-29). Jak libva řešit v kroku 2, viz otázka 4.
2. ~~Výchozí hodnota „Hardwarové dekódování“ na Linuxu~~ → po kroku 2 „Automaticky“ s náhradou softwarem (rozhodnuto
   2026-11-29).
3. ~~Raspberry Pi 4 – `h264_v4l2m2m`~~ → ne; měří se zátěž CPU na Raspberry Pi 5, při potřebě nový úkol (rozhodnuto
   2026-11-29).
4. ~~libva v kroku 2~~ → libva (MIT) přibalená v AppImage a `.tar.gz`, závislost balíčků deb / rpm / AUR, ve Flatpaku
   z runtime; bez ovladače VAAPI software (rozhodnuto 2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Fork změřil softwarové dekódování na x64 a připravil podklad pro VA-API (původní úkol T-263). Uživatel forku 2026-11-29 rozhodl VA-API neimplementovat, což se rozchází s krokem 2 tohoto úkolu (T-254 otázka 12). Měření na Raspberry Pi 5 chybí. Původní úkoly forku: T-263 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-263 (done)

> Linux – hardwarové dekódování kamery – měření softwaru a podklad pro rozhodnutí o VA-API. Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-263 otázka 1):** na Linuxu zatím jen softwarové dekódování („Automaticky“ =
> software); o VA-API se rozhodne až po měření. Úkol zůstává průzkumem (P3); implementace VA-API by byla nový úkol po
> rozhodnutí uživatele.

### Cíl
Rozhodnout, zda volba „Hardwarové dekódování: Automaticky“ (T-203, T-204) na Linuxu znamená software, nebo VA-API.
Dnes `HardwareDecoderSelection.Select` rozlišuje jen macOS (VideoToolbox) a „jinde“ (software, Windows čeká na měření
T-125 / D3D11VA T-206) – Linux tedy dekóduje softwarově.

### Rozsah
- Změřit na Linuxu (simulátor + skutečná kamera tiskárny, rozlišení 1080p a více oken) CPU a paměť softwarového dekódování
  stejnou metodikou jako T-205 (macOS) / T-206 (Windows).
- Podklad pro rozhodnutí o VA-API (bez implementace): co by znamenalo `--enable-vaapi` v buildu T-256 (dynamické
  načítání `libva` – licence MIT, dopad na zásadu „bez externích knihoven“ z T-202), podpora ovladačů (Intel/AMD, NVIDIA
  přes `nvidia-vaapi-driver`) na distribucích matice z T-270, odhad práce. Doporučení architekta/agenta do poznámek.
- `HardwareDecoderSelection`: pokrýt testem, že Linux při „Automaticky“ dekóduje softwarově (dnes větev „jinde“);
  případné rozlišení OS výčtem místo `bool isMacOS` jen pokud to test vyžaduje.

### Akceptační kritéria
- [x] Měření softwarového dekódování na Linuxu zapsané v poznámkách (CPU %, paměť, počet oken) – simulátor 720p / 1080p,
      0 / 1 / 2 okna; se skutečnou kamerou tiskárny (na tomto stroji žádná) → přesunuto do T-270
- [x] Podklad pro rozhodnutí o VA-API (licence, ovladače, odhad) v poznámkách; nová otázka pro uživatele zapsaná do
      oddílu otevřených otázek a předaná v závěrečné zprávě
- [x] Test: na Linuxu „Automaticky“ = software
- [x] `docs/architecture.md` oddíl „Hardwarové dekódování kamery“ doplněn o Linux
- [x] `dotnet build` a `dotnet test` bez chyb a varování

### Otevřené otázky
- (rozhodnuto 2026-11-28: zatím jen software)
- **Otázka 2 (2026-11-29): VA-API na Linuxu ano / ne? Rozhodnutí uživatele 2026-11-29: ne, jen software.** Podklad: `docs/hw-decoding.md`, oddíl „Linux – měření
  a podklad pro VA-API (T-263)“. Doporučení agenta: ne, „Automaticky“ na Linuxu zůstává software (v okně kamery VA-API
  na měřeném stroji nic neušetří, malý náhled −3 až −8 bodů jádra na kameru; +40–50 MB paměti, nová systémová
  závislost `libva`, bez níž by nešla ani softwarová kamera, ~3–6 dní práce). Pokud ano: nový úkol s volbou varianty
  balení (přibalená vlastní libva / libva ze systému / druhá sada knihoven FFmpeg).

### Poznámky k implementaci
Hotovo 2026-11-29 na M5 (CachyOS, jádro 7.3, KDE Plasma 6 Wayland; AMD Ryzen 7 PRO 7840U, Radeon 780M, Mesa 26.3.1,
libva 2.24). Celé tabulky, postup a podklad: `docs/hw-decoding.md`, oddíl „Linux – měření a podklad pro VA-API (T-263)“;
krátce `docs/architecture.md` (oddíl „Hardwarové dekódování kamery“, bod Linux).

**Měření (aplikace Debug v izolovaném testovacím režimu, FFmpeg T-256, dva simulátory 720p / 1080p, 25 fps, 15 s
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
`NEEDED libva.so.2` + `libva-drm.so.2` (FFmpeg libva nenačítá přes `dlopen`), což porušuje zásadu T-202 / T-256 „jen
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
