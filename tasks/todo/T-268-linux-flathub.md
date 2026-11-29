---
id: T-268
title: Linux – Flathub (manifest, offline zdroje NuGet a FFmpeg, oprávnění sandboxu, AppStream)
status: todo
owner: qa-reviewer + ui-dev
priority: P3
platform: linux
depends_on: [T-257, T-258, T-259, T-262, T-264, T-266]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254 – Flathub je jeden ze čtyř kanálů balení.

## Cíl
LayerPeek jde nainstalovat z Flathubu pro `x86_64` a `aarch64`; Flatpak se sestaví ze zdrojů bez přístupu k síti
(požadavek Flathubu), aplikace v sandboxu sleduje tiskárny, ukládá hesla, posílá notifikace, má tray ikonu, kameru
a autostart a žádá jen nutná oprávnění.

## Rozsah
- **Manifest** (`<app-id>.yml`, ID podle T-259 otázka 3 / otázka 1 zde): runtime `org.freedesktop.Platform` (nebo
  `org.kde.Platform` / `org.gnome.Platform` – otázka 2) a SDK s rozšířením .NET
  (`org.freedesktop.Sdk.Extension.dotnet<verze>` – ověřit, zda už existuje rozšíření pro .NET 11; Native AOT potřebuje
  clang / LLVM z SDK nebo rozšíření `llvm<verze>`).
- **Offline zdroje:** NuGet balíčky vygenerované `flatpak-dotnet-generator.py` z https://github.com/flatpak/flatpak-builder-tools
  (`nuget-sources.json`, obnovit při každé změně `Directory.Packages.props`), tarball FFmpeg jako zdroj modulu (stejný
  připnutý tarball a příznaky jako T-256), build bez sítě (`dotnet publish --source` z lokální složky). Build FFmpeg přes
  `build/FFmpeg.targets` vs. samostatný modul manifestu – rozhodnout při implementaci podle toho, co Flathub dovolí,
  a zapsat do poznámek.
- **Oprávnění (`finish-args`):** `--share=network` (PrusaLink, RTSP), `--socket=x11` / `--socket=fallback-x11`
  + `--socket=wayland` (podle T-260 otázka 2), `--talk-name=org.kde.StatusNotifierWatcher` (tray; Flathub ho povoluje
  pro tray ikony), notifikace podle T-258 otázka 1, Secret Service přes portál (libsecret, T-257) – žádné
  `--talk-name=org.freedesktop.secrets`, pokud není nutné, Background portal (T-259), `--system-talk-name=org.freedesktop.login1`
  (T-262), `--device=dri` (VAAPI, T-263), přístup ke složce nahrávek (portál FileChooser / `xdg-videos`). Každé oprávnění
  zdůvodnit v poznámkách (Flathub review).
- **Aktualizace:** v sandboxu žádný Velopack; chování kontroly aktualizací podle T-264 otázka 1.
- **AppStream metainfo** (sdílí T-266 / T-267): popis, snímky obrazovky (URL na GitHub, `docs/images/<lang>/`),
  vydání (`<releases>` z `CHANGELOG.md`), OARS, licence `GPL-3.0-only`, `developer` s ID; `appstreamcli validate`
  a `flatpak-builder-lint` bez chyb.
- **Postup odeslání na Flathub** (pull request do `flathub/flathub`, poté vlastní repozitář `flathub/<app-id>`) a
  aktualizace manifestu při každém vydání – v `docs/release.md`; odeslání a správu dělá uživatel.
- **Testy:** lokální `flatpak-builder --sandbox` build pro x86_64 (aarch64 podle T-254 otázka 2 nebo přes Flathub
  buildbot), spuštění a ruční kontrola funkcí v sandboxu (→ T-270).

## Akceptační kritéria
- [ ] Manifest v repozitáři; `flatpak-builder` sestaví aplikaci offline (bez sítě během buildu)
- [ ] `flatpak-builder-lint` (manifest i repozitář) a `appstreamcli validate` bez chyb
- [ ] V sandboxu fungují: sledování tiskárny, uložení hesla, notifikace, tray ikona, kamera, autostart (ručně → T-270)
- [ ] Oprávnění zdůvodněná v poznámkách, žádné navíc
- [ ] Postup odeslání na Flathub a aktualizace při vydání v `docs/release.md`
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **ID aplikace a vydavatel na Flathubu:** `io.github.<vlastník-repozitáře>.LayerPeek` (bez vlastní domény, ověření přes
   GitHub), nebo ID s vlastní doménou? Kdo bude na Flathubu uvedený jako vývojář a správce (účet uživatele)?
   Flathub u aplikací třetích stran vyžaduje, aby je odesílal autor nebo s jeho souhlasem – autor je uživatel.
2. **Runtime:** `org.freedesktop.Platform` (nejmenší, Avalonia nepotřebuje Qt ani GTK), nebo `org.kde.Platform` /
   `org.gnome.Platform`?
3. **Verifikace na Flathubu** (odznak „ověřeno“ přes GitHub nebo doménu) – chce ji uživatel?

## Poznámky k implementaci
(vyplní agent po dokončení)
