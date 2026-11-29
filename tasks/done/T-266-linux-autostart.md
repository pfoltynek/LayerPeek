---
id: T-266
title: Linux – spuštění po přihlášení (XDG Autostart)
status: done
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
- [x] Zapnutí volby vytvoří platný `.desktop` soubor, vypnutí ho odstraní; po přihlášení se aplikace spustí s ikonou
      v panelu (kombinace matice z T-270) – soubor a zapnutí/vypnutí testy; skutečné přihlášení → přesunuto do T-270
- [x] První spuštění z AppImage nabídne autostart jednou; mimo AppImage je vypnutý (testy)
- [x] Odinstalace (T-265) odstraní i soubor autostartu
- [x] Testy (formát souboru, cesty `XDG_CONFIG_HOME`, AppImage `Exec`), testovací režim nesahá do skutečné složky
- [x] `docs/architecture.md` – řádek „Autostart, balení“ doplněn o Linux
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
Hotovo 2026-11-29 na M5 (CachyOS, KDE Plasma 6 Wayland).

- `Platform/Linux/XdgAutostart` (`IAutostart`, `IAutostartState`): `$XDG_CONFIG_HOME/autostart/LayerPeek.desktop`
  (`AppDataPaths.GetDefaultAutostartDirectory`, přes `AppEnvironment.AutostartDirectory`; testovací režim složka
  `autostart` v testovací datové složce, úklid `TestAutostartCleanup` a guard `AppEnvironmentTests`). Obsah: `Type`, `Name`,
  `Comment`, `Icon=LayerPeek`, `Terminal=false`, `X-GNOME-Autostart-enabled=true`, `Exec`/`TryExec` na soubor AppImage
  a značka `X-LayerPeek-AppImage` (sdílené `LinuxDesktopIntegration.ForAppImage` / `MarkerOf` z T-265); bez `Hidden`.
  Vypnutí smaže jen vlastní soubor; cizí soubor stejného jména = `Unknown` (nesmaže se), `Hidden=true` nebo
  `X-GNOME-Autostart-enabled=false` = vypnuto. `UpdateIfMoved` opraví `Exec` po přesunu AppImage (jen zapnutý soubor).
- Composition: `AppServices.CreateLinuxAutostart` – jen spustitelný soubor aplikace; testovací režim stand-in (spouští
  běžící soubor); produkce jen AppImage (`VelopackInstallation.IsInstalledLinux`), jinak volba zakázaná s důvodem
  `SettingsNeedsAppImage`. Popisek „Spouštět po přihlášení“ (`SettingsStartAfterLogin`, `SettingsViewModel.UsesLinuxTerms`).
- Dialog prvního spuštění (`AppMenuOfferWindow`) teď „Nastavit LayerPeek“ se dvěma zaškrtnutými volbami (nabídka aplikací,
  spuštění po přihlášení) a tlačítky „Teď ne“ / „Použít“; bez autostartu v běhu se jeho volba nezobrazí. Odpověď se
  zapamatuje značkou z T-265 (nabídka se neopakuje), aktualizace volbu nemění. „Odinstalovat…“ smaže i autostart.
  Při startu AppImage se `Exec` autostartu opraví po přesunu. 4 nové texty a nové znění titulku a zprávy dialogu v 8 jazycích.
- Start po přihlášení dřív než panel: aplikace čeká na hostitele SNI až 30 s (`TrayHostWait`, T-256); skutečné přihlášení
  na matici → T-270.
- Testy: `XdgAutostartTests` (formát, zapnutí/vypnutí, cizí a vypnutý soubor, přesun, kdo dostane jakou volbu),
  `TestAutostartCleanupTests`, `AppMenuWindowsUiTests` (Použít podle zaškrtnutí, bez autostartu skrytý, 8 jazyků, zalomené
  volby neoříznuté), `SettingsAppMenuUiTests.TheLinuxAutostartTextsFitInEveryLanguage`.
- **Přesunuto do T-270:** přihlášení s autostartem na M1–M5 (ikona v panelu i při pozdním panelu, nástroje prostředí),
  přesun AppImage a vypnutí v nástroji prostředí.
