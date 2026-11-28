---
id: T-266
title: Linux – spuštění po přihlášení (XDG Autostart)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-256, T-265]
---

## Cíl
Volba „Spustit po přihlášení“ v Nastavení (`IAutostart`, T-017 Windows / T-019 macOS) funguje i na Linuxu. Dnes Linux
nemá implementaci a volba je nedostupná.

## Rozsah
- Implementace `IAutostart` (+ `IAutostartState`, pokud ji Nastavení čte) v `src/LayerPeek.App/Platform/Linux/` podle
  specifikace Desktop Application Autostart (https://specifications.freedesktop.org/autostart-spec/latest/): soubor
  `$XDG_CONFIG_HOME/autostart/<id>.desktop` s `Exec` na spustitelný soubor (u AppImage cesta z proměnné `APPIMAGE`, ne do
  dočasného připojení), `X-GNOME-Autostart-enabled`, bez `Hidden=true`.
- Výchozí stav (Windows: zapne hook instalace, aktualizace volbu nemění) – podle balení z T-265.
- Zastaralá cesta (AppImage přesunutý jinam): při startu zkontrolovat a opravit `Exec`, pokud je volba zapnutá.
- Testovací režim: soubor v testovací datové složce (vzor `TestAutostartCleanup`), nikdy skutečný `~/.config/autostart`.
- Start po přihlášení dřív, než je panel s hostitelem SNI připravený – ověřit s T-256 (ikona se musí objevit).
- Flatpak (jen pokud T-265 otázka 1 = Flatpak): portál `org.freedesktop.portal.Background.RequestBackground` s autostart.

## Akceptační kritéria
- [ ] Zapnutí volby vytvoří platný `.desktop` soubor, vypnutí ho odstraní; po přihlášení se aplikace spustí s ikonou
      v panelu (prostředí z T-256 otázky 1)
- [ ] Odinstalace (T-265) odstraní i soubor autostartu
- [ ] Testy (formát souboru, cesty `XDG_CONFIG_HOME`, AppImage `Exec`), testovací režim nesahá do skutečné složky
- [ ] `docs/architecture.md` – řádek „Autostart, balení“ doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Výchozí hodnota volby na Linuxu** – (a) zapnuto po instalaci jako na Windows; (b) vypnuto (AppImage nemá instalaci,
   kdy by se zapnula). **Doporučení:** podle T-265: s instalací/prvním spuštěním zapnout jako Windows, u ručního `.tar.gz`
   vypnuto.

## Poznámky k implementaci
(vyplní agent po dokončení)
