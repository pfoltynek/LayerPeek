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
> Ubuntu 24.04 GNOME (s AppIndicator), Fedora KDE, Pop!_OS COSMIC, Raspberry Pi OS 64bit (Pi 4 / Pi 5)**; ostatní
> distribuce a plochy jsou „best effort“ (chyby se opravují, netestuje se). Obdoba T-125 (Windows) a T-127 (macOS).

## Cíl
Sběrný úkol pro kritéria úkolů `linux`, která potřebují ruční ověření uživatelem nebo běh na konkrétní distribuci,
ploše nebo na Raspberry Pi. Body se sem přesouvají podle pravidel „Sběrné ověřovací úkoly“ v `tasks/README.md`
(„→ přesunuto do T-270“); každý bod má zaškrtávací pole, původní úkol a kritérium a krátký postup.

## Rozsah
- Předpoklad: VM nebo počítač s každým systémem referenční sady (stav „čistá instalace + aktualizace“), simulátor
  `tools/PrusaSimulator` dostupný v síti, pro oddíl tiskárny skutečná tiskárna s PrusaLink.
- Postup: `docs/linux-manual-testing.md` (založí první úkol, který sem přesune bod; obdoba
  `docs/windows-manual-testing.md`), případně skript `tools/linux-verify.ps1` (otázka 1).
- Oddíly (body přibývají při přesunu z původních úkolů):
  1. Aplikace bez instalace (T-255, T-260, T-261, T-262): tray a menu na každé ploše, chybějící hostitel tray na GNOME
     bez rozšíření, okna kamery na XWayland, druhé spuštění, uspání a zamčení.
  2. Platformní služby (T-257, T-258, T-259): hesla, notifikace, autostart po přihlášení.
  3. Kamera (T-256, T-263): RTSP, nahrávání, dashcam, timelapse na x64 a Raspberry Pi 4 / 5, VAAPI.
  4. Instalace a aktualizace (T-264, T-266, T-267, T-268): AppImage + aktualizace Velopackem, deb, rpm, AUR, Flathub.
  5. Vydání: zkušební vydání s Linuxem (T-266), jen s výslovným souhlasem uživatele (zapisuje na GitHub).

## Akceptační kritéria
(body se doplňují při přesunu z původních úkolů ve tvaru
`- [ ] **<oddíl><písmeno>** (T-XXX, „<kritérium>“) – <systém / plocha>: <postup>`)

## Otevřené otázky
1. **Automatizace:** má vzniknout `tools/linux-verify.ps1` s kontrolami jako `tools/macos-verify.ps1` (T-105, T-208;
   např. přes AT-SPI / `xdotool` / `dbus-send`), nebo stačí ruční postup v `docs/linux-manual-testing.md`?
2. **Prostředí pro ověřování:** VM (které hypervizory – Hyper-V, VirtualBox, UTM na Macu, Proxmox?) a fyzický Raspberry Pi
   4 a 5 – které má uživatel k dispozici? Ověřuje se Pop!_OS COSMIC ve VM (COSMIC potřebuje akceleraci 3D)?

## Poznámky k implementaci
(vyplní agent po dokončení)
