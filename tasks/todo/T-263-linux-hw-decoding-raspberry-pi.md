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
      nový text ve všech 8 jazycích); build FFmpeg ani balíčky nezávisí na libva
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
(vyplní agent po dokončení)
