---
id: T-265
title: Linux – balení, instalace, aktualizace a vydání (`linux-x64` v GitHub Releases)
status: todo
owner: qa-reviewer + ui-dev
priority: P2
platform: linux
depends_on: [T-264]
---

## Cíl
Uživatel Linuxu si LayerPeek stáhne z GitHub Releases, nainstaluje, spustí z nabídky aplikací a dostává aktualizace stejně
jako na Windows/macOS (T-017, T-019, T-055, T-058, T-181). Dnes nic z toho pro Linux neexistuje: `ReleaseOs`
(`src/LayerPeek.App/Updates/ReleaseOs.cs`) vrací pro Linux `null`, `VelopackInstallation` zná jen Windows a macOS,
`scripts/release-*.ps1` neznají Linux.

## Rozsah
- Formát balíčku podle otázky 1; skript v `scripts/` (vzor `release-build.ps1`) vytvoří balíček + `SHA256SUMS-linux.txt`,
  podepsaný feed aktualizací (`releases.linux-x64.json` + `.sig`, T-181), `build-info.json`, zdrojový archiv FFmpeg
  (`ffmpeg-source-<verze>-linux.tar.xz`, T-199) pro LGPL.
- Integrace do prostředí: soubor `.desktop` (název, ikona, `Categories`, `StartupWMClass`, `X-GNOME-UsesNotifications`),
  ikony v `hicolor` (PNG 16–512 + SVG; ui-designer ověří vykreslení), AppStream metainfo jen pokud otázka 1 = Flatpak.
- Aktualizace: `ReleaseOs.Linux` (kontrola nových verzí na GitHubu filtruje podle `SHA256SUMS-<os>.txt`, T-113);
  Velopack na Linuxu (AppImage, https://docs.velopack.io/packaging/operating-systems/linux: aktualizace se stáhne do
  `/var/tmp` a nahradí `.AppImage`, v chráněné složce přes `pkexec`; integraci do nabídky Velopack nedělá) – nebo jiný
  mechanismus podle otázky 1; `VelopackInstallation.IsInstalledLinux`; hooky instalace/odinstalace (`VelopackStartup`).
- Nahrání do stejného GitHub vydání jako Windows/macOS (`release-upload.ps1`, `release-publish.ps1`), kontrola, že vydání
  bez Linuxu (sestavené jen na Windows/Macu) zůstává platné.
- Odinstalace: co se smaže (aplikace, `.desktop`, autostart T-266), co zůstane (nastavení, klíčenka).
- Testy: Pester pro skripty, unit testy `ReleaseOs`/`VelopackInstallation` pro Linux; E2E aktualizace (obdoba
  `MacUpdateE2ETests`) jen pokud to otázka 1 dovolí – jinak ruční bod v T-270.

## Akceptační kritéria
- [ ] Skript vydání na Linuxu vytvoří balíček podle rozhodnutí, kontrolní součty a podepsaný feed; Pester testy projdou
- [ ] Instalace na referenční distribuci (T-253 otázka 2): aplikace je v nabídce aplikací s ikonou a spustí se
- [ ] Aktualizace z verze N na N+1 přes testovací feed funguje (automaticky, nebo jako ruční bod v T-270)
- [ ] Kontrola aktualizací na Linuxu hlásí jen vydání, která obsahují `SHA256SUMS-linux.txt`
- [ ] Odinstalace podle dokumentace odstraní aplikaci a integraci do prostředí
- [ ] Licence nových nástrojů/závislostí (např. `appimagetool`, Velopack pro Linux) ověřené a zapsané v poznámkách
- [ ] `docs/architecture.md` (řádky „Autostart, balení“ a „Vydání“) a `docs/velopack.md` doplněné o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Formát balíčku a kanál** (blokuje úkol). Možnosti:
   (a) **AppImage přes Velopack** – jeden soubor pro všechny distribuce, stejný mechanismus aktualizací a podepsaného feedu
       jako Windows/macOS, nutná vlastní integrace do nabídky (nebo AppImageLauncher), potřebuje FUSE 2 nebo
       `--appimage-extract-and-run`;
   (b) **`.tar.gz`** s instalačním skriptem do `~/.local` – jednoduché, bez automatické aktualizace (jen notifikace
       o nové verzi jako mimo instalaci dnes);
   (c) **Flatpak (Flathub)** – sandbox, nutné portály (notifikace, autostart přes Background portal, soubory; T-259,
       T-266), aktualizace dělá Flatpak, review Flathubu;
   (d) **`.deb` / `.rpm` / AUR** – nativní pro vybrané distribuce, víc formátů k udržování, aktualizace přes správce
       balíčků.
   **Doporučení:** (a) + (b) jako záloha (stejný archiv bez Velopacku); (c)/(d) případně později komunitou.
2. **Kdy vydat Linux** – (a) až s kamerou (T-262); (b) MVP bez kamery jako „preview“ (předběžné vydání); (c) až po
   celém rozpadu T-253 až T-270. **Doporučení:** (a) – kamera je hlavní funkce; pokud se T-262 zdrží, (b).
3. **Podpis balíčku** – stačí podepsaný feed (T-181) a `SHA256SUMS`, nebo také podpis GPG / Sigstore pro distribuce?
   **Doporučení:** stačí jako na ostatních OS (podpis kódu je odložený, T-075).

## Poznámky k implementaci
(vyplní agent po dokončení)
