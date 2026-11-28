---
id: T-266
title: Linux – spuštění po přihlášení (XDG Autostart)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-256, T-265]
---

> **Rozhodnutí uživatele 2026-11-28 (T-266 otázka 1):** výchozí stav autostartu se řídí balením: u AppImage (jediný
> formát, T-265) se autostart **nabídne při prvním spuštění**; mimo AppImage (vývoj, `dotnet run`) je vypnutý.

## Cíl
Volba „Spustit po přihlášení“ v Nastavení (`IAutostart`, T-017 Windows / T-019 macOS) funguje i na Linuxu. Dnes Linux
nemá implementaci a volba je nedostupná.

## Rozsah
- Implementace `IAutostart` (+ `IAutostartState`, pokud ji Nastavení čte) v `src/LayerPeek.App/Platform/Linux/` podle
  specifikace Desktop Application Autostart (https://specifications.freedesktop.org/autostart-spec/latest/): soubor
  `$XDG_CONFIG_HOME/autostart/<id>.desktop` s `Exec` na spustitelný soubor (u AppImage cesta z proměnné `APPIMAGE`, ne do
  dočasného připojení), `X-GNOME-Autostart-enabled`, bez `Hidden=true`.
- Výchozí stav: při prvním spuštění z AppImage nabídnout zapnutí (dialog / krok prvního spuštění společný s integrací do
  nabídky aplikací z T-265, návrh ui-designer, lokalizované texty ve všech `Strings.*.resx`); odpověď se zapamatuje a
  nabídka se už neopakuje; aktualizace volbu nemění (jako Windows).
- Zastaralá cesta (AppImage přesunutý jinam): při startu zkontrolovat a opravit `Exec`, pokud je volba zapnutá.
- Testovací režim: soubor v testovací datové složce (vzor `TestAutostartCleanup`), nikdy skutečný `~/.config/autostart`.
- Start po přihlášení dřív, než je panel s hostitelem SNI připravený – ověřit s T-256 (ikona se musí objevit).

## Akceptační kritéria
- [ ] Zapnutí volby vytvoří platný `.desktop` soubor, vypnutí ho odstraní; po přihlášení se aplikace spustí s ikonou
      v panelu (kombinace matice z T-270)
- [ ] První spuštění z AppImage nabídne autostart jednou; mimo AppImage je vypnutý (testy)
- [ ] Odinstalace (T-265) odstraní i soubor autostartu
- [ ] Testy (formát souboru, cesty `XDG_CONFIG_HOME`, AppImage `Exec`), testovací režim nesahá do skutečné složky
- [ ] `docs/architecture.md` – řádek „Autostart, balení“ doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
