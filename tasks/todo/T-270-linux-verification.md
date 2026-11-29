---
id: T-270
title: Linux – ověření na referenční sadě (sběrný úkol: Debian 13 KDE, Ubuntu 24.04 GNOME, Fedora KDE, Pop!_OS COSMIC, Raspberry Pi OS 64bit)
status: todo
owner: qa-reviewer
priority: P2
platform: linux
depends_on: [T-255, T-266]
---

> Rozhodnutí uživatele 2026-11-29 (T-254): před každým vydáním se ručně ověřuje referenční sada **Debian 13 KDE,
> Ubuntu 24.04 GNOME (s AppIndicator), Fedora KDE, Pop!_OS COSMIC, Raspberry Pi OS 64bit na Raspberry Pi 5**; ostatní
> distribuce, plochy a Raspberry Pi 4 jsou „best effort“ (chyby se opravují, netestuje se; Pi 4 rozhodnuto 2026-11-29). Obdoba T-125 (Windows) a T-127 (macOS).

## Cíl
Sběrný úkol pro kritéria úkolů `linux`, která potřebují ruční ověření uživatelem nebo běh na konkrétní distribuci,
ploše nebo na Raspberry Pi. Body se sem přesouvají podle pravidel „Sběrné ověřovací úkoly“ v `tasks/README.md`
(„→ přesunuto do T-270“); každý bod má zaškrtávací pole, původní úkol a kritérium a krátký postup.

## Rozsah
- **Prostředí** (rozhodnuto 2026-11-29): VM Hyper-V / VirtualBox na Windows pro referenční sadu `linux-x64` (Debian 13
  KDE, Ubuntu 24.04 GNOME, Fedora KDE, Pop!_OS COSMIC), VM UTM / Parallels na Macu pro `linux-arm64` a **Raspberry Pi 5
  s Raspberry Pi OS 64bit** (uživatel ho pořídí; Raspberry Pi OS zůstává v referenční sadě). Každý systém ve stavu
  „čistá instalace + aktualizace“; simulátor `tools/PrusaSimulator` dostupný v síti, pro oddíl tiskárny skutečná
  tiskárna s PrusaLink. Build vydání běží v kontejneru (T-266), ne v těchto VM.
- **Postup:** jen ruční návod `docs/linux-manual-testing.md` (rozhodnuto 2026-11-29; založí první úkol, který sem
  přesune bod; obdoba `docs/windows-manual-testing.md`). Skript `tools/linux-verify.ps1` nevzniká.
- **Pravidlo pro COSMIC** (rozhodnuto 2026-11-29): Pop!_OS COSMIC se nejdřív zkusí ve VM (Hyper-V / VirtualBox, se 3D
  akcelerací, pokud ji hypervizor nabízí). Pokud tam nepoběží použitelně (plocha se nespustí, tray nebo okna nejdou
  ověřit), **Pop!_OS COSMIC se stane „best effort“**: zapsat do T-254, `tasks/README.md`, `docs/architecture.md`
  a podkladů pro příručku (T-269) a z referenční sady ho vyřadit.
- Oddíly (body přibývají při přesunu z původních úkolů):
  1. Aplikace bez instalace (T-255, T-260, T-261, T-262): tray a menu na každé ploše, chybějící hostitel tray na GNOME
     bez rozšíření, okna kamery na XWayland, druhé spuštění, uspání a zamčení.
  2. Platformní služby (T-257, T-258, T-259): hesla, notifikace, autostart po přihlášení.
  3. Kamera (T-256, T-263): RTSP, nahrávání, dashcam, timelapse na x64 a Raspberry Pi 5 (software, měření zátěže
     CPU), po kroku 2 T-263 VAAPI na x64.
  4. Instalace a aktualizace (T-264, T-266, T-267, T-268): AppImage + aktualizace Velopackem, deb, rpm, AUR, Flathub.
  5. Vydání: zkušební vydání s Linuxem (T-266), jen s výslovným souhlasem uživatele (zapisuje na GitHub). Po průchodu
     celé referenční sady se v README a příručkách odstraní označení beta (T-269).

## Akceptační kritéria
(body se doplňují při přesunu z původních úkolů ve tvaru
`- [ ] **<oddíl><písmeno>** (T-XXX, „<kritérium>“) – <systém / plocha>: <postup>`)

## Otevřené otázky
1. ~~Automatizace~~ → jen ruční postup v `docs/linux-manual-testing.md`, bez `tools/linux-verify.ps1` (rozhodnuto
   2026-11-29).
2. ~~Prostředí pro ověřování~~ → VM Hyper-V / VirtualBox na Windows (referenční sada x64, včetně Pop!_OS COSMIC), VM
   UTM / Parallels na Macu (`linux-arm64`), Raspberry Pi 5 s Raspberry Pi OS 64bit; Raspberry Pi OS zůstává
   v referenční sadě (rozhodnuto 2026-11-29).
3. ~~Raspberry Pi 4 v referenční sadě~~ → Pi 4 je „best effort“, referenční sada má jen Raspberry Pi 5 (rozhodnuto
   2026-11-29).
4. ~~COSMIC ve VM~~ → zkusit ve VM; pokud tam nepoběží použitelně, Pop!_OS COSMIC se stane „best effort“ (rozhodnuto
   2026-11-29, pravidlo výše).

## Poznámky k implementaci
(vyplní agent po dokončení)
