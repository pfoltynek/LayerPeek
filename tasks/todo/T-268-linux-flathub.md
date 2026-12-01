---
id: T-268
title: Linux – Flathub (manifest, offline zdroje NuGet a FFmpeg, oprávnění sandboxu, AppStream)
status: todo
owner: qa-reviewer + ui-dev
priority: P3
platform: linux
depends_on: [T-257, T-258, T-259, T-262, T-264, T-266]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254 – Flathub je jeden ze čtyř kanálů balení. Rozhodnuto 2026-11-29:
> ID `io.github.pfoltynek.LayerPeek`, vydavatel uživatel přes GitHub, runtime `org.freedesktop.Platform`, žádost
> o ověření vývojáře na Flathubu.

## Cíl
LayerPeek jde nainstalovat z Flathubu pro `x86_64` a `aarch64`; Flatpak se sestaví ze zdrojů bez přístupu k síti
(požadavek Flathubu), aplikace v sandboxu sleduje tiskárny, ukládá hesla, posílá notifikace, má tray ikonu, kameru
a autostart a žádá jen nutná oprávnění.

## Rozsah
- **Manifest** `io.github.pfoltynek.LayerPeek.yml` (rozhodnuto 2026-11-29): runtime **`org.freedesktop.Platform`**
  a SDK `org.freedesktop.Sdk` s rozšířením .NET
  (`org.freedesktop.Sdk.Extension.dotnet<verze>` – ověřit, zda už existuje rozšíření pro .NET 11; Native AOT potřebuje
  clang / LLVM z SDK nebo rozšíření `llvm<verze>`).
- **Offline zdroje:** NuGet balíčky vygenerované `flatpak-dotnet-generator.py` z https://github.com/flatpak/flatpak-builder-tools
  (`nuget-sources.json`, obnovit při každé změně `Directory.Packages.props`), tarball FFmpeg jako zdroj modulu (stejný
  připnutý tarball a příznaky jako T-256), build bez sítě (`dotnet publish --source` z lokální složky). Build FFmpeg přes
  `build/FFmpeg.targets` vs. samostatný modul manifestu – rozhodnout při implementaci podle toho, co Flathub dovolí,
  a zapsat do poznámek.
- **Oprávnění (`finish-args`):** `--share=network` (PrusaLink, RTSP), `--socket=x11` (aplikace vždy na X11 / XWayland,
  T-260 otázka 2 – žádné `--socket=wayland` ani `fallback-x11`), `--talk-name=org.kde.StatusNotifierWatcher` (tray;
  Flathub ho povoluje pro tray ikony), notifikace přes portál `org.freedesktop.portal.Notification` (T-258 otázka 1 –
  žádné `--talk-name=org.freedesktop.Notifications`), hesla `--talk-name=org.freedesktop.secrets` (T-257 otázka 4,
  rozhodnuto 2026-11-29 – stejný kód jako mimo sandbox; zdůvodnit v review), Background portal (T-259), `--system-talk-name=org.freedesktop.login1`
  (T-262), `--device=dri` jen po kroku 2 T-263 (VAAPI, libva z runtime; fáze 1 bez něj), přístup ke složce nahrávek (portál
  FileChooser / `xdg-videos`). Každé oprávnění
  zdůvodnit v poznámkách (Flathub review).
- **Aktualizace:** v sandboxu žádný Velopack; kontrola aktualizací je ve Flatpaku **vypnutá** (T-264 otázka 1,
  rozhodnuto 2026-11-29). Autostart je výchozí zapnutý přes Background portal při prvním spuštění (T-259).
- **AppStream metainfo** (sdílí T-266 / T-267): popis, snímky obrazovky (URL na GitHub, `docs/images/<lang>/`),
  vydání (`<releases>` z `CHANGELOG.md`), OARS, licence `GPL-3.0-only`, `developer` s ID (`io.github.pfoltynek`)
  a jménem uživatele; `appstreamcli validate`
  a `flatpak-builder-lint` bez chyb.
- **Postup odeslání na Flathub** (pull request do `flathub/flathub`, poté vlastní repozitář
  `flathub/io.github.pfoltynek.LayerPeek`) a aktualizace manifestu při každém vydání – v `docs/release.md`; odeslání
  a správu dělá uživatel jako vydavatel (účet GitHub).
- **Ověření vývojáře** (rozhodnuto 2026-11-29): po přijetí aplikace požádat o ověření na Flathubu (pro ID
  `io.github.<účet>` přes přihlášení účtem GitHub) – postup v `docs/release.md`, provádí uživatel.
- **Testy:** lokální `flatpak-builder --sandbox` build pro x86_64 (aarch64 staví buildbot Flathubu; lokálně případně
  ve VM arm64 na Macu, T-270), spuštění a ruční kontrola funkcí v sandboxu (→ T-270).

## Akceptační kritéria
- [ ] Manifest v repozitáři; `flatpak-builder` sestaví aplikaci offline (bez sítě během buildu)
- [ ] `flatpak-builder-lint` (manifest i repozitář) a `appstreamcli validate` bez chyb
- [ ] V sandboxu fungují: sledování tiskárny, uložení hesla, notifikace, tray ikona, kamera, autostart (ručně → T-270)
- [ ] Oprávnění zdůvodněná v poznámkách, žádné navíc
- [ ] Manifest `io.github.pfoltynek.LayerPeek.yml` s runtime `org.freedesktop.Platform`; `finish-args` bez Waylandu
      a bez `org.freedesktop.Notifications`, s `--talk-name=org.freedesktop.secrets`
- [ ] Postup odeslání na Flathub, aktualizace při vydání a žádosti o ověření vývojáře v `docs/release.md`
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~ID aplikace a vydavatel na Flathubu~~ → `io.github.pfoltynek.LayerPeek`, vydavatel uživatel přes GitHub (rozhodnuto
   2026-11-29).
2. ~~Runtime~~ → `org.freedesktop.Platform` (rozhodnuto 2026-11-29).
3. ~~Verifikace na Flathubu~~ → ano, požádat o ověření vývojáře (rozhodnuto 2026-11-29).
4. ~~Hesla v sandboxu~~ → `--talk-name=org.freedesktop.secrets`, stejný kód jako mimo sandbox (rozhodnuto 2026-11-29,
   T-257 otázka 4).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): Fork Flathub nemá; balení je otevřená otázka v T-254 otázka 6. Původní úkoly forku: –. Odchylky od plánu jsou otevřené otázky v T-254.
