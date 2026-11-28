---
id: T-254
title: Linux – umístění nastavení, logů a mezipaměti (XDG Base Directory)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-253]
---

## Cíl
Rozhodnout a zavést, kde LayerPeek na Linuxu ukládá nastavení, data, logy a mezipaměť – dřív, než vyjde první linuxové
sestavení (později by šlo o migraci dat uživatelů).

Současný stav (`src/LayerPeek.Core/Settings/AppDataPaths.cs`): mimo macOS se používají `SpecialFolder.ApplicationData` a
`SpecialFolder.LocalApplicationData`, což na Linuxu .NET mapuje na `$XDG_CONFIG_HOME` (`~/.config`) a `$XDG_DATA_HOME`
(`~/.local/share`). Výsledek: nastavení a data v `~/.config/LayerPeek`, logy v `~/.local/share/LayerPeek/logs`,
mezipaměť v `~/.local/share/LayerPeek/cache`. Specifikace XDG Base Directory
(https://specifications.freedesktop.org/basedir-spec/latest/) má pro mezipaměť `$XDG_CACHE_HOME` (`~/.cache`) a pro stav
a logy `$XDG_STATE_HOME` (`~/.local/state`).

## Rozsah
- Podle odpovědi na otázku 1 upravit `AppDataPaths` (větev pro Linux, `OperatingSystem.IsLinux()`), komentáře a testy
  v `tests/LayerPeek.Core.Tests` (proměnné `XDG_*` nastavené, nenastavené, relativní cesta = podle specifikace ignorovat).
- Zkontrolovat ostatní místa, která skládají cesty podle OS: složka nahrávek kamery
  (`Core/Cameras/Recording/CameraRecordingFolders.cs`, `ICameraRecordingStorage.cs` – skrytí složky tečkou, volné místo na
  svazku), `AppEnvironment` (testovací datová složka), `LogFile` (název mutexu), umístění socketu jediné instance
  (T-257). Výchozí složka nahrávek (`CameraRecordingFolders`, rozhodnutí uživatele 2026-11-03) je mimo Windows/macOS
  „složka videí uživatele nebo `~/Videos`“ přes `SpecialFolder.MyVideos`; ověřit, že na Linuxu respektuje
  `XDG_VIDEOS_DIR` z `~/.config/user-dirs.dirs` (lokalizovaný název, např. „Videa“), a pokrýt testem.
- Aktualizovat `docs/architecture.md` (oddíl Linux) a podklad pro uživatelskou příručku (T-269).

## Akceptační kritéria
- [ ] Na Linuxu se nastavení, logy a mezipaměť ukládají do složek podle rozhodnutí (otázka 1), pokryto testy
- [ ] Výchozí složka nahrávek na Linuxu odpovídá `XDG_VIDEOS_DIR` (náhrada `~/Videos`), pokryto testem
- [ ] Windows a macOS cesty beze změny (stávající testy procházejí)
- [ ] Testovací režim (`LAYERPEEK_TEST_DATA_DIR`) na Linuxu nesahá do skutečných složek uživatele
- [ ] `docs/architecture.md` popisuje linuxové cesty
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Složky na Linuxu** (blokuje úkol). Možnosti: (a) ponechat výchozí mapování .NET (vše pod `~/.config` a
   `~/.local/share`); (b) plné XDG: nastavení `$XDG_CONFIG_HOME/LayerPeek`, mezipaměť `$XDG_CACHE_HOME/LayerPeek`, logy
   `$XDG_STATE_HOME/LayerPeek/logs`, ostatní data (`windows.json`, stav aktualizací…) `$XDG_STATE_HOME` nebo
   `$XDG_DATA_HOME`. **Doporučení:** (b) – mezipaměť v `~/.cache` je zvykem (vylučuje se ze záloh, smí se mazat), zatím
   bez uživatelů na Linuxu tedy bez migrace.

## Poznámky k implementaci
(vyplní agent po dokončení)
