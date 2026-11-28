---
id: T-263
title: Linux – hardwarové dekódování kamery (VA-API) – průzkum a měření
status: todo
owner: core-dev
priority: P3
platform: linux
depends_on: [T-262]
---

## Cíl
Rozhodnout, zda volba „Hardwarové dekódování: Automaticky“ (T-203, T-204) na Linuxu znamená software, nebo VA-API.
Dnes `HardwareDecoderSelection.Select` rozlišuje jen macOS (VideoToolbox) a „jinde“ (software, Windows čeká na měření
T-125 / D3D11VA T-206) – Linux tedy dekóduje softwarově.

## Rozsah
- Změřit na Linuxu (simulátor + skutečná kamera tiskárny, rozlišení 1080p a více oken) CPU a paměť softwarového dekódování
  stejnou metodikou jako T-205 (macOS) / T-206 (Windows).
- Pokud uživatel zvolí VA-API (otázka 1): FFmpeg build T-262 s `--enable-vaapi` (dynamicky načítá `libva` LGPL/MIT – ověřit
  licence a dopad na „bez externích knihoven“ z T-202), `AV_HWDEVICE_TYPE_VAAPI`, kopie snímků
  (`av_hwframe_transfer_data`), náhrada softwarem při chybě (`HardwareDecodingPolicy`), Debug testovací přepínač jako T-206.
- `HardwareDecoderSelection` rozšířit o Linux tak, aby se rozhodovalo podle OS výčtem, ne `bool isMacOS` (testy).

## Akceptační kritéria
- [ ] Měření softwarového dekódování na Linuxu zapsané v poznámkách (CPU %, paměť, počet oken)
- [ ] Rozhodnutí uživatele (otázka 1) zapsané; podle něj buď jen dokumentace, nebo implementace VA-API s náhradou
      softwarem a testy
- [ ] `docs/architecture.md` oddíl „Hardwarové dekódování kamery“ doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Dekódování na Linuxu** (blokuje implementační část). (a) Jen software (jako Windows dnes); (b) VA-API při „Automaticky“
   (Intel/AMD; NVIDIA jen přes `nvidia-vaapi-driver`); (c) VA-API jen ručně za Debug přepínačem jako D3D11VA (T-206).
   **Doporučení:** (a) pro první vydání, rozhodnout podle měření.

## Poznámky k implementaci
(vyplní agent po dokončení)
