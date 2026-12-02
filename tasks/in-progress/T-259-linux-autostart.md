---
id: T-259
title: Linux – spouštění po přihlášení (XDG autostart, ve Flatpaku Background portal)
status: in-progress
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
      smaže; po přihlášení se aplikace spustí (KDE, GNOME, XFCE, Cinnamon, COSMIC, labwc → ruční část v T-270) (fork: fork: soubor `LayerPeek.desktop` místo `io.github.pfoltynek.LayerPeek.desktop`, viz T-254 otázka 9; jinak hotové)
- [x] AppImage: `Exec` míří na soubor `.AppImage`, ne na dočasný mount; po přesunu souboru se `Exec` při startu tiše
      opraví (test) (fork: `XdgAutostart.UpdateIfMoved`)
- [ ] Flatpak: volba volá Background portal (test s falešným portálem; skutečný běh v T-268 / T-270) (fork: chybí (Flatpak, T-254 otázka 6))
- [ ] Výchozí stav: první spuštění zapne autostart u AppImage / deb / rpm / AUR / Flatpaku, u `.tar.gz` ne; po ručním
      vypnutí se znovu nezapne (testy); žádný zápis do `/etc/xdg/autostart` (fork: odchylka: fork autostart u AppImage při prvním spuštění nabídne, viz T-254 otázka 9)
- [x] Testy po sobě nic nenechají v `~/.config/autostart` uživatele
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. ~~Výchozí stav autostartu na Linuxu; `/etc/xdg/autostart` u balíčků?~~ → jako instalátor na Windows: výchozí zapnuto
   u AppImage / deb / rpm / AUR / Flatpaku, jen pro uživatele (`~/.config/autostart`, žádné `/etc/xdg/autostart`);
   `.tar.gz` bez autostartu jako ZIP na Windows (rozhodnuto 2026-11-29).
2. ~~AppImage přesunutý na jiné místo~~ → aplikace při startu tiše opraví cestu v autostart souboru (rozhodnuto
   2026-11-29).
3. ~~ID aplikace~~ → `io.github.pfoltynek.LayerPeek` pro `.desktop`, notifikace, Flatpak a AppStream (rozhodnuto
   2026-11-29).

## Poznámky k implementaci

2026-12-01 (fork, přečíslování na sérii upstreamu): XDG autostart je hotový ve forku (původní úkol T-266) včetně opravy cesty po přesunu AppImage. Původní úkoly forku: T-266 (plné znění v příloze níže). Odchylky od plánu jsou otevřené otázky v T-254.

## Příloha: původní úkol forku T-266 (done)

> Linux – spuštění po přihlášení (XDG Autostart). Odkazy na úkoly v textu jsou už přečíslované na sérii upstreamu.

> **Rozhodnutí uživatele 2026-11-28 (T-259 otázka 1):** výchozí stav autostartu se řídí balením: u AppImage (jediný
> formát, T-266) se autostart **nabídne při prvním spuštění**; mimo AppImage (vývoj, `dotnet run`) je vypnutý.

### Cíl
Volba „Spustit po přihlášení“ v Nastavení (`IAutostart`, T-017 Windows / T-019 macOS) funguje i na Linuxu. Dnes Linux
nemá implementaci a volba je nedostupná.

### Rozsah
- Implementace `IAutostart` (+ `IAutostartState`, pokud ji Nastavení čte) v `src/LayerPeek.App/Platform/Linux/` podle
  specifikace Desktop Application Autostart (https://specifications.freedesktop.org/autostart-spec/latest/): soubor
  `$XDG_CONFIG_HOME/autostart/<id>.desktop` s `Exec` na spustitelný soubor (u AppImage cesta z proměnné `APPIMAGE`, ne do
  dočasného připojení), `X-GNOME-Autostart-enabled`, bez `Hidden=true`.
- Výchozí stav: při prvním spuštění z AppImage nabídnout zapnutí (dialog / krok prvního spuštění společný s integrací do
  nabídky aplikací z T-266, návrh ui-designer, lokalizované texty ve všech `Strings.*.resx`); odpověď se zapamatuje a
  nabídka se už neopakuje; aktualizace volbu nemění (jako Windows).
- Zastaralá cesta (AppImage přesunutý jinam): při startu zkontrolovat a opravit `Exec`, pokud je volba zapnutá.
- Testovací režim: soubor v testovací datové složce (vzor `TestAutostartCleanup`), nikdy skutečný `~/.config/autostart`.
- Start po přihlášení dřív, než je panel s hostitelem SNI připravený – ověřit s T-260 (ikona se musí objevit).

### Akceptační kritéria
- [x] Zapnutí volby vytvoří platný `.desktop` soubor, vypnutí ho odstraní; po přihlášení se aplikace spustí s ikonou
      v panelu (kombinace matice z T-270) – soubor a zapnutí/vypnutí testy; skutečné přihlášení → přesunuto do T-270
- [x] První spuštění z AppImage nabídne autostart jednou; mimo AppImage je vypnutý (testy)
- [x] Odinstalace (T-266) odstraní i soubor autostartu
- [x] Testy (formát souboru, cesty `XDG_CONFIG_HOME`, AppImage `Exec`), testovací režim nesahá do skutečné složky
- [x] `docs/architecture.md` – řádek „Autostart, balení“ doplněn o Linux
- [x] `dotnet build` a `dotnet test` bez chyb a varování

### Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

### Poznámky k implementaci
Hotovo 2026-11-29 na M5 (CachyOS, KDE Plasma 6 Wayland).

- `Platform/Linux/XdgAutostart` (`IAutostart`, `IAutostartState`): `$XDG_CONFIG_HOME/autostart/LayerPeek.desktop`
  (`AppDataPaths.GetDefaultAutostartDirectory`, přes `AppEnvironment.AutostartDirectory`; testovací režim složka
  `autostart` v testovací datové složce, úklid `TestAutostartCleanup` a guard `AppEnvironmentTests`). Obsah: `Type`, `Name`,
  `Comment`, `Icon=LayerPeek`, `Terminal=false`, `X-GNOME-Autostart-enabled=true`, `Exec`/`TryExec` na soubor AppImage
  a značka `X-LayerPeek-AppImage` (sdílené `LinuxDesktopIntegration.ForAppImage` / `MarkerOf` z T-266); bez `Hidden`.
  Vypnutí smaže jen vlastní soubor; cizí soubor stejného jména = `Unknown` (nesmaže se), `Hidden=true` nebo
  `X-GNOME-Autostart-enabled=false` = vypnuto. `UpdateIfMoved` opraví `Exec` po přesunu AppImage (jen zapnutý soubor).
- Composition: `AppServices.CreateLinuxAutostart` – jen spustitelný soubor aplikace; testovací režim stand-in (spouští
  běžící soubor); produkce jen AppImage (`VelopackInstallation.IsInstalledLinux`), jinak volba zakázaná s důvodem
  `SettingsNeedsAppImage`. Popisek „Spouštět po přihlášení“ (`SettingsStartAfterLogin`, `SettingsViewModel.UsesLinuxTerms`).
- Dialog prvního spuštění (`AppMenuOfferWindow`) teď „Nastavit LayerPeek“ se dvěma zaškrtnutými volbami (nabídka aplikací,
  spuštění po přihlášení) a tlačítky „Teď ne“ / „Použít“; bez autostartu v běhu se jeho volba nezobrazí. Odpověď se
  zapamatuje značkou z T-266 (nabídka se neopakuje), aktualizace volbu nemění. „Odinstalovat…“ smaže i autostart.
  Při startu AppImage se `Exec` autostartu opraví po přesunu. 4 nové texty a nové znění titulku a zprávy dialogu v 8 jazycích.
- Start po přihlášení dřív než panel: aplikace čeká na hostitele SNI až 30 s (`TrayHostWait`, T-260); skutečné přihlášení
  na matici → T-270.
- Testy: `XdgAutostartTests` (formát, zapnutí/vypnutí, cizí a vypnutý soubor, přesun, kdo dostane jakou volbu),
  `TestAutostartCleanupTests`, `AppMenuWindowsUiTests` (Použít podle zaškrtnutí, bez autostartu skrytý, 8 jazyků, zalomené
  volby neoříznuté), `SettingsAppMenuUiTests.TheLinuxAutostartTextsFitInEveryLanguage`.
- **Přesunuto do T-270:** přihlášení s autostartem na M1–M5 (ikona v panelu i při pozdním panelu, nástroje prostředí),
  přesun AppImage a vypnutí v nástroji prostředí.
