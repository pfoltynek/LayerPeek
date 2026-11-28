---
id: T-254
title: Linux – umístění nastavení, dat, logů a mezipaměti (XDG Base Directory)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (T-254 otázka 1):** plné rozložení XDG – nastavení `$XDG_CONFIG_HOME/LayerPeek`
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
  svazku), `AppEnvironment` (testovací datová složka), `LogFile` (název mutexu). Socket jediné instance řeší T-257
  (`$XDG_RUNTIME_DIR`). Výchozí složka nahrávek (`CameraRecordingFolders`, rozhodnutí uživatele 2026-11-03) je mimo
  Windows/macOS „složka videí uživatele nebo `~/Videos`“ přes `SpecialFolder.MyVideos`; ověřit, že na Linuxu respektuje
  `XDG_VIDEOS_DIR` z `~/.config/user-dirs.dirs` (lokalizovaný název, např. „Videa“), a pokrýt testem.
- Aktualizovat `docs/architecture.md` (oddíl Linux) a podklad pro uživatelskou příručku (T-269).

## Akceptační kritéria
- [ ] Na Linuxu: nastavení v `$XDG_CONFIG_HOME/LayerPeek`, data v `$XDG_DATA_HOME/LayerPeek`, mezipaměť
      v `$XDG_CACHE_HOME/LayerPeek`, logy v `$XDG_STATE_HOME/LayerPeek/logs`; výchozí hodnoty bez proměnných i relativní
      hodnoty pokryté testy
- [ ] Výchozí složka nahrávek na Linuxu odpovídá `XDG_VIDEOS_DIR` (náhrada `~/Videos`), pokryto testem
- [ ] Windows a macOS cesty beze změny (stávající testy procházejí)
- [ ] Testovací režim (`LAYERPEEK_TEST_DATA_DIR`) na Linuxu nesahá do skutečných složek uživatele
- [ ] `docs/architecture.md` popisuje linuxové cesty
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
(vyplní agent po dokončení)
