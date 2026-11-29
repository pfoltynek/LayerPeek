---
id: T-259
title: Linux – spouštění po přihlášení (XDG autostart, ve Flatpaku Background portal)
status: todo
owner: ui-dev
priority: P3
platform: linux
depends_on: [T-254, T-255, T-264]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Protějšky: `StartupShortcutAutostart` (Windows, T-017),
> `LoginItemAutostart` (macOS, T-019).

## Cíl
Volba „Spouštět po přihlášení“ v Nastavení funguje i na Linuxu: mimo sandbox přes soubor
`$XDG_CONFIG_HOME/autostart/io.github.pfoltynek.LayerPeek.desktop` podle Desktop Application Autostart Specification
(https://specifications.freedesktop.org/autostart-spec/latest/), ve Flatpaku přes portál
`org.freedesktop.portal.Background.RequestBackground` s `autostart: true`
(https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Background.html).

## Rozsah
- **`IAutostart` pro Linux** v `src/LayerPeek.App/Platform/Linux/`, registrace v `AppServices` podle OS a kanálu
  distribuce (rozpoznání kanálu z T-264: AppImage, Flatpak, balíček deb / rpm / AUR, `.tar.gz` / vývoj; závislost na
  T-264 potvrzena uživatelem 2026-11-29).
- **ID aplikace** (rozhodnuto 2026-11-29): `io.github.pfoltynek.LayerPeek` – název souboru `.desktop`, `StartupWMClass`,
  hint `desktop-entry` notifikací (T-258), ID Flatpaku a AppStream (T-266, T-267, T-268).
- **Jen pro uživatele** (rozhodnuto 2026-11-29): autostart vždy jen v `$XDG_CONFIG_HOME/autostart` (výchozí
  `~/.config/autostart`) aktuálního uživatele; balíčky deb / rpm / AUR **nezapisují** `/etc/xdg/autostart`.
- **XDG autostart:** soubor `.desktop` s `Exec=` na **skutečnou spustitelnou cestu kanálu**: AppImage = cesta z proměnné
  `APPIMAGE` (ne dočasný mount `/tmp/.mount_*`), deb/rpm = `/usr/bin/layerpeek` (podle T-267), jinak cesta procesu.
  Klíče `Type=Application`, `Name`, `Icon`, `X-GNOME-Autostart-enabled=true`, `NoDisplay=true`. Zápis atomicky,
  čtení stavu = existence souboru a shoda `Exec`. Přesun AppImage (jiná cesta než v `Exec`) → aplikace při
  startu **tiše opraví `Exec`** na aktuální cestu z `APPIMAGE` (rozhodnuto 2026-11-29), jen pokud je autostart zapnutý;
  záznam do logu, žádný dialog.
- **Flatpak:** `RequestBackground` s `reason` (lokalizovaný text), `autostart`, `commandline`; portál ukáže dialog
  povolení; stav volby nejde z portálu přečíst – pamatovat si poslední výsledek v nastavení.
- **Výchozí stav** (rozhodnuto 2026-11-29, jako instalátor na Windows T-017 / T-201): u **AppImage, deb, rpm, AUR
  a Flatpaku** je autostart **výchozí zapnutý** – zapne ho aplikace při prvním spuštění daným uživatelem (Linux nemá
  hook instalace; značka „výchozí stav už použit“ v nastavení, aby se po ručním vypnutí znovu nezapínal). U **`.tar.gz`**
  se autostart sám nezapíná (jako ZIP na Windows), volba v Nastavení funguje. Ve Flatpaku první spuštění zavolá
  Background portal (dialog povolení ukáže portál).
- **Testy:** zápis/čtení/smazání souboru v dočasném `XDG_CONFIG_HOME`; výchozí stav podle kanálu (tabulka); tichá
  oprava `Exec` po přesunu AppImage; escapování `Exec` podle Desktop Entry
  Specification (mezery v cestě AppImage); falešný portál pro Flatpak.
- **Dokumentace:** `docs/architecture.md` (řádek Autostart pro Linux).

## Akceptační kritéria
- [ ] Zapnutí volby vytvoří platný `~/.config/autostart/io.github.pfoltynek.LayerPeek.desktop` (`desktop-file-validate` bez chyb), vypnutí ho
      smaže; po přihlášení se aplikace spustí (KDE, GNOME, XFCE, Cinnamon, COSMIC, labwc → ruční část v T-270)
- [ ] AppImage: `Exec` míří na soubor `.AppImage`, ne na dočasný mount; po přesunu souboru se `Exec` při startu tiše
      opraví (test)
- [ ] Flatpak: volba volá Background portal (test s falešným portálem; skutečný běh v T-268 / T-270)
- [ ] Výchozí stav: první spuštění zapne autostart u AppImage / deb / rpm / AUR / Flatpaku, u `.tar.gz` ne; po ručním
      vypnutí se znovu nezapne (testy); žádný zápis do `/etc/xdg/autostart`
- [ ] Testy po sobě nic nenechají v `~/.config/autostart` uživatele
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Výchozí stav autostartu na Linuxu; `/etc/xdg/autostart` u balíčků?~~ → jako instalátor na Windows: výchozí zapnuto
   u AppImage / deb / rpm / AUR / Flatpaku, jen pro uživatele (`~/.config/autostart`, žádné `/etc/xdg/autostart`);
   `.tar.gz` bez autostartu jako ZIP na Windows (rozhodnuto 2026-11-29).
2. ~~AppImage přesunutý na jiné místo~~ → aplikace při startu tiše opraví cestu v autostart souboru (rozhodnuto
   2026-11-29).
3. ~~ID aplikace~~ → `io.github.pfoltynek.LayerPeek` pro `.desktop`, notifikace, Flatpak a AppStream (rozhodnuto
   2026-11-29).

## Poznámky k implementaci
(vyplní agent po dokončení)
