---
id: T-263
title: Linux – hardwarové dekódování kamery – měření softwaru a podklad pro rozhodnutí o VA-API
status: todo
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
- [ ] Měření softwarového dekódování na Linuxu zapsané v poznámkách (CPU %, paměť, počet oken)
- [ ] Podklad pro rozhodnutí o VA-API (licence, ovladače, odhad) v poznámkách; nová otázka pro uživatele zapsaná do
      oddílu otevřených otázek a předaná v závěrečné zprávě
- [ ] Test: na Linuxu „Automaticky“ = software
- [ ] `docs/architecture.md` oddíl „Hardwarové dekódování kamery“ doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28; po měření vznikne nová otázka „VA-API ano/ne“)

## Poznámky k implementaci
(vyplní agent po dokončení)
