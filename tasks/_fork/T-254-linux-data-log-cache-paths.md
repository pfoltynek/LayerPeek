---
id: T-255
title: Linux – umístění nastavení, dat, logů a mezipaměti (XDG Base Directory)
status: done
owner: core-dev
priority: P2
platform: linux
depends_on: [T-255]
---

> **Rozhodnutí uživatele 2026-11-28 (T-255 otázka 1):** plné rozložení XDG – nastavení `$XDG_CONFIG_HOME/LayerPeek`
> (`~/.config`), data `$XDG_DATA_HOME/LayerPeek` (`~/.local/share`), mezipaměť `$XDG_CACHE_HOME/LayerPeek` (`~/.cache`),
> logy `$XDG_STATE_HOME/LayerPeek/logs` (`~/.local/state`). Bez migrace (na Linuxu zatím nejsou uživatelé).

## Cíl
Zavést, kde LayerPeek na Linuxu ukládá nastavení, data, logy a mezipaměť – dřív, než vyjde první linuxové sestavení.

Současný stav (`src/LayerPeek.Core/Settings/AppDataPaths.cs`): mimo macOS se používají `SpecialFolder.ApplicationData` a
`SpecialFolder.LocalApplicationData`, což na Linuxu .NET mapuje na `$XDG_CONFIG_HOME` (`~/.config`) a `$XDG_DATA_HOME`
(`~/.local/share`). Dnešní výsledek: nastavení i data v `~/.config/LayerPeek`, logy v `~/.local/share/LayerPeek/logs`,
mezipaměť v `~/.local/share/LayerPeek/cache`. Specifikace: https://specifications.freedesktop.org/basedir-spec/latest/.

## Rozsah
- `AppDataPaths`: linuxová větev (`OperatingSystem.IsLinux()`) podle rozhodnutí; proměnné `XDG_*` nenastavené nebo
  s relativní cestou → podle specifikace výchozí cesta pod `$HOME`.
- Rozdělit, co je „nastavení“ (`settings.json`) a co „data“ (`windows.json`, `update-state.json`, stav kamer, historie
  telemetrie…): dnes je vše v jedné datové složce (`GetDefaultDirectory`). Na Linuxu nastavení do `~/.config/LayerPeek`,
  ostatní data aplikace do `~/.local/share/LayerPeek`; Windows a macOS beze změny. Pokud by rozdělení vyžadovalo změnu
  rozhraní v Core, zapsat návrh do poznámek a držet ho za `AppDataPaths`/`AppEnvironment` (žádná logika OS mimo ně).
- Zkontrolovat ostatní místa, která skládají cesty podle OS: složka nahrávek kamery
  (`Core/Cameras/Recording/CameraRecordingFolders.cs`, `ICameraRecordingStorage.cs` – skrytí složky tečkou, volné místo na
  svazku), `AppEnvironment` (testovací datová složka), `LogFile` (název mutexu). Socket jediné instance řeší T-261
  (`$XDG_RUNTIME_DIR`). Výchozí složka nahrávek (`CameraRecordingFolders`, rozhodnutí uživatele 2026-11-03) je mimo
  Windows/macOS „složka videí uživatele nebo `~/Videos`“ přes `SpecialFolder.MyVideos`; ověřit, že na Linuxu respektuje
  `XDG_VIDEOS_DIR` z `~/.config/user-dirs.dirs` (lokalizovaný název, např. „Videa“), a pokrýt testem.
- Aktualizovat `docs/architecture.md` (oddíl Linux) a podklad pro uživatelskou příručku (T-269).

## Akceptační kritéria
- [x] Na Linuxu: nastavení v `$XDG_CONFIG_HOME/LayerPeek`, data v `$XDG_DATA_HOME/LayerPeek`, mezipaměť
      v `$XDG_CACHE_HOME/LayerPeek`, logy v `$XDG_STATE_HOME/LayerPeek/logs`; výchozí hodnoty bez proměnných i relativní
      hodnoty pokryté testy
- [x] Výchozí složka nahrávek na Linuxu odpovídá `XDG_VIDEOS_DIR` (náhrada `~/Videos`), pokryto testem
- [x] Windows a macOS cesty beze změny (stávající testy procházejí) (kód Windows/macOS beze změny; běh testů na nich →
      přesunuto do T-277 a T-278)
- [x] Testovací režim (`LAYERPEEK_TEST_DATA_DIR`) na Linuxu nesahá do skutečných složek uživatele
- [x] `docs/architecture.md` popisuje linuxové cesty
- [x] `dotnet build` a `dotnet test` bez chyb a varování (Linux, hostitel i kontejner: build 0/0; 11 648 testů,
      jediná selhání 156 chybějících snímků `Snapshots/linux/` z T-260)

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
- `Core/Settings/XdgDirectories` (nový): čisté funkce `BaseDirectory` (proměnná `XDG_*` jen jako absolutní cesta, jinak
  výchozí cesta pod `$HOME` podle specifikace) a `UserDirectory` (řádky `KEY="$HOME/…"` / `KEY="/…"` z `user-dirs.dirs`,
  poslední přiřazení vyhrává, hodnota rovná domovské složce = vypnutá složka → nic). Prostředí a obsah souboru dostávají
  jako vstup, takže testy nemění proměnné procesu.
- `AppDataPaths`: linuxové větve `GetDefaultDirectory` (`$XDG_DATA_HOME/LayerPeek`), nová `GetDefaultSettingsDirectory`
  (Linux `$XDG_CONFIG_HOME/LayerPeek`, jinde = datová složka), `GetDefaultLogDirectory` (`$XDG_STATE_HOME/LayerPeek/logs`),
  `GetDefaultCacheDirectory` (`$XDG_CACHE_HOME/LayerPeek`), testovatelná `LinuxDirectory(variable, environment, home)`.
- Rozdělení nastavení a dat bez nového rozhraní v Core: `AppEnvironment.SettingsDirectory()` (testovací režim = testovací
  složka) a `JsonSettingsStore` v composition rootu i v `CreateDefault` ji používají; všechno ostatní (`windows.json`,
  `camera-windows.json`, obrázky tiskáren, stav aktualizací, detekce, testovací úložiště hesel…) dál `DataDirectory()`.
  Obrázky tiskáren (`FilePrinterImageStore`) zůstávají v datové složce – na Windows/macOS tak dál leží vedle
  `settings.json`, na Linuxu jsou to uživatelská data v `~/.local/share`.
- Nahrávky: `CameraRecordingFolders.DefaultRoot` na Linuxu čte `$XDG_CONFIG_HOME/user-dirs.dirs` (`XDG_VIDEOS_DIR`,
  lokalizovaný název), jinak `~/Videos`; testovatelná `LinuxDefaultRoot(userDirs, home)`. Vlastní čtení místo
  `SpecialFolder.MyVideos`, které na Linuxu vrací prázdnou cestu, když složka zatím neexistuje.
- Bez změny: `ICameraRecordingStorage` (skrytí značky tečkou funguje na Linuxu jako na macOS, volné místo podle nejbližší
  existující složky), název mutexu logu (`LogFile`), socket jediné instance (T-261 ho přesune do `$XDG_RUNTIME_DIR`;
  dnes v datové složce, na Linuxu tedy nově v `~/.local/share/LayerPeek`).
- Bez migrace (rozhodnutí uživatele): dosavadní linuxová umístění (`~/.config/LayerPeek` pro vše, logy a mezipaměť
  v `~/.local/share/LayerPeek`) nikdo nepoužíval.
- Testy: `XdgDirectoriesTests` (nový), linuxové větve a výchozí/relativní hodnoty v `AppDataPathsTests`, složka videí
  v `CameraRecordingFoldersTests`, `SettingsDirectory` v `AppEnvironmentTests`; čisté funkce běží na všech OS.
- Windows a macOS: cesty se nemění (`GetDefaultSettingsDirectory` = `GetDefaultDirectory`); ověření stávajících testů na
  těch OS → T-277 / T-278.
- Podklad pro příručku (T-269): nastavení `~/.config/LayerPeek/settings.json`, data `~/.local/share/LayerPeek`, logy
  `~/.local/state/LayerPeek/logs`, mezipaměť `~/.cache/LayerPeek`, nahrávky ve složce Videa (podle `user-dirs.dirs`)
  `/LayerPeek`; proměnné `XDG_*` je přesměrují.
- Uzavřeno 2026-11-28: ověření na Windows a macOS přesunuto do T-277 a T-278.
