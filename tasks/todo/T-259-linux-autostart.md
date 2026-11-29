---
id: T-259
title: Linux – spouštění po přihlášení (XDG autostart, ve Flatpaku Background portal)
status: todo
owner: ui-dev
priority: P3
platform: linux
depends_on: [T-254, T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Protějšky: `StartupShortcutAutostart` (Windows, T-017),
> `LoginItemAutostart` (macOS, T-019).

## Cíl
Volba „Spouštět po přihlášení“ v Nastavení funguje i na Linuxu: mimo sandbox přes soubor
`$XDG_CONFIG_HOME/autostart/<app-id>.desktop` podle Desktop Application Autostart Specification
(https://specifications.freedesktop.org/autostart-spec/latest/), ve Flatpaku přes portál
`org.freedesktop.portal.Background.RequestBackground` s `autostart: true`
(https://flatpak.github.io/xdg-desktop-portal/docs/doc-org.freedesktop.portal.Background.html).

## Rozsah
- **`IAutostart` pro Linux** v `src/LayerPeek.App/Platform/Linux/`, registrace v `AppServices` podle OS a kanálu
  distribuce (Flatpak = proměnná `FLATPAK_ID` / soubor `/.flatpak-info`).
- **XDG autostart:** soubor `.desktop` s `Exec=` na **skutečnou spustitelnou cestu kanálu**: AppImage = cesta z proměnné
  `APPIMAGE` (ne dočasný mount `/tmp/.mount_*`), deb/rpm = `/usr/bin/layerpeek` (podle T-267), jinak cesta procesu.
  Klíče `Type=Application`, `Name`, `Icon`, `X-GNOME-Autostart-enabled=true`, `NoDisplay=true`. Zápis atomicky,
  čtení stavu = existence souboru a shoda `Exec`. Přesun AppImage (jiná cesta) → volba ukáže „zapnuto, ale neplatná
  cesta“ / opraví se při dalším startu (otázka 2).
- **Flatpak:** `RequestBackground` s `reason` (lokalizovaný text), `autostart`, `commandline`; portál ukáže dialog
  povolení; stav volby nejde z portálu přečíst – pamatovat si poslední výsledek v nastavení.
- **Výchozí stav:** na Windows zapíná autostart hook instalace (T-017, T-201). Na Linuxu žádný instalátor u AppImage ani
  Flatpaku není – otázka 1.
- **Testy:** zápis/čtení/smazání souboru v dočasném `XDG_CONFIG_HOME`; escapování `Exec` podle Desktop Entry
  Specification (mezery v cestě AppImage); falešný portál pro Flatpak.
- **Dokumentace:** `docs/architecture.md` (řádek Autostart pro Linux).

## Akceptační kritéria
- [ ] Zapnutí volby vytvoří platný `~/.config/autostart/<app-id>.desktop` (`desktop-file-validate` bez chyb), vypnutí ho
      smaže; po přihlášení se aplikace spustí (KDE, GNOME, XFCE, Cinnamon, COSMIC, labwc → ruční část v T-270)
- [ ] AppImage: `Exec` míří na soubor `.AppImage`, ne na dočasný mount
- [ ] Flatpak: volba volá Background portal (test s falešným portálem; skutečný běh v T-268 / T-270)
- [ ] Výchozí stav podle odpovědi na otázku 1
- [ ] Testy po sobě nic nenechají v `~/.config/autostart` uživatele
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Výchozí stav autostartu na Linuxu:** zapnout při prvním spuštění (obdoba hooku instalace na Windows), nebo nechat
   vypnutý, dokud ho uživatel nezapne? U balíčků deb/rpm/AUR zapnout pro všechny uživatele přes `/etc/xdg/autostart`,
   nebo ne?
2. **AppImage přesunutý na jiné místo:** při startu tiše opravit `Exec` v autostart souboru, nebo jen ukázat stav
   v Nastavení?
3. **ID aplikace** pro název souboru `.desktop` (a pro notifikace, Flatpak, AppStream): stejné jako ID Flathubu z T-268
   (např. `io.github.<vlastník>.LayerPeek`)? Rozhodnutí sdílí T-258, T-266, T-267, T-268.

## Poznámky k implementaci
(vyplní agent po dokončení)
