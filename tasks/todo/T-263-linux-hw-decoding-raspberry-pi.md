---
id: T-263
title: Linux – hardwarové dekódování H.264 (VAAPI) a výkon kamery na Raspberry Pi 4 / 5
status: todo
owner: core-dev
priority: P3
platform: linux
depends_on: [T-256]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Navazuje na T-192 (průzkum), T-203 (sdílený základ, VideoToolbox),
> T-204 (volba „Hardwarové dekódování“), T-206 (D3D11VA). `HardwareDecoderSelection` / `HardwareDecodingPolicy` dnes
> rozlišují jen macOS a „ostatní“.

## Cíl
Na Linuxu x64 s GPU Intel / AMD umí kamera dekódovat H.264 přes VAAPI (volba „Automaticky“ podle stejných pravidel jako
na Windows / macOS) a na Raspberry Pi je změřené, jak si vede softwarové dekódování (Pi 5 nemá hardwarový dekodér
H.264, Pi 4 má V4L2 M2M, ne VAAPI), aby příručka mohla uvést realistická doporučení (počet kamer, profil snímkové
frekvence T-185 / T-249).

## Rozsah
- **Build FFmpeg (T-256):** `--enable-vaapi --enable-hwaccel=h264_vaapi` vyžaduje při překladu hlavičky libva a za běhu
  `libva.so.2` (+ `libva-drm.so.2`; MIT). Bez libva v systému by se `libavcodec` vůbec nenačetl – rozhodnout, jak tomu
  předejít (otázka 1). Test stejné sady funkcí (T-256) řádky `hwaccel` vynechává.
- **Výběr dekodéru:** `HardwareDecoderSelection` / `HardwareDecodingPolicy` rozšířit o Linux (`AV_HWDEVICE_TYPE_VAAPI`,
  render node `/dev/dri/renderD128`, ověření `FFmpegRuntime` „built && decoder“); chyba otevření zařízení = tichý
  přechod na software se záznamem do logu (jako D3D11VA). Výchozí hodnota „Automaticky“ na Linuxu = otázka 2.
- **Raspberry Pi 4 – V4L2 M2M:** dekodér `h264_v4l2m2m` (`--enable-v4l2-m2m`) je jiný mechanismus než hwaccel (vlastní
  dekodér, ne `hw_device_ctx`) – otázka 3, bez rozhodnutí se neimplementuje.
- **Měření:** CPU a latence na Pi 5 a Pi 4 (software), na x64 s Intel iGPU (software vs. VAAPI) pro 1 a 2 kamery,
  profily malého náhledu (T-249) – postup jako v T-205 / T-206, výsledky do `docs/hw-decoding.md`.
- **Flatpak:** VAAPI v sandboxu přes `--device=dri` a ovladače z rozšíření GL runtime (T-268).

## Akceptační kritéria
- [ ] VAAPI na x64 (Intel nebo AMD) dekóduje živý stream simulátoru i skutečné kamery; chyba zařízení = software
      s logem (test s falešným zařízením)
- [ ] Aplikace se spustí a kamera funguje softwarově i na systému bez libva / bez GPU (podle otázky 1)
- [ ] Měření Pi 4, Pi 5 a x64 zapsané v `docs/hw-decoding.md`; doporučení pro příručku předané do T-269
- [ ] Rozhodnutí o V4L2 M2M (otázka 3) zapsané; implementace jen pokud ji uživatel schválí
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Závislost na libva:** (a) VAAPI zapnout a `libva2` uvést jako povinnou závislost balíčků (AppImage by ji musel
   přibalit nebo předpokládat), (b) VAAPI zapnout, ale libva načítat dynamicky až za běhu (vyžaduje úpravu buildu
   FFmpeg / vlastní zavaděč – složitější), (c) na Linuxu ve fázi 1 jen softwarové dekódování?
2. **Výchozí hodnota „Hardwarové dekódování“ na Linuxu:** Automaticky (VAAPI, kde je), nebo Vypnuto do měření (jako
   Windows před T-125)?
3. **Raspberry Pi 4 – `h264_v4l2m2m`:** podporovat (další cesta dekódování jen pro Pi 4, Pi 5 ji nemá), nebo zůstat
   u softwaru?

## Poznámky k implementaci
(vyplní agent po dokončení)
