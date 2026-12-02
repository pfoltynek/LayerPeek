---
id: T-278
title: macOS – plná kontrola větve `feature/linux-support` před sloučením do develop
status: todo
owner: qa-reviewer
priority: P2
platform: macos
depends_on: []
---

> **Rozhodnutí uživatele 2026-11-28:** místo přesouvání jednotlivých bodů do uzavřeného sběrného úkolu T-125 vzniknou
> nové úkoly s plnou kontrolou na Windows (T-277) a na macOS (tento) na konci implementace linuxové větve. Uzavřené
> úkoly se znovu neotevírají.

> **Kdy:** až budou ostatní úkoly linuxové série (T-254 až T-270, T-274 až T-276, T-279 až T-284) hotové, těsně před sloučením `feature/linux-support` do `develop` (po posledním
> sloučení `develop` do větve). `depends_on` je prázdné, protože žádný úkol `macos` nesmí záviset na úkolu `linux`
> (pravidlo v CLAUDE.md); pořadí hlídá tato poznámka.

## Cíl
Na konci implementace portu na Linux (T-254 až T-270 a T-274 až T-284 v integrační větvi `feature/linux-support`) a **před jejím
sloučením do `develop`** ověřit, že port nic nerozbil na macOS (`osx-arm64`): celá kontrola jako před vydáním. Port mění sdílený kód
(např. `ThirdPartyLicenses` a jeho testy v T-255, výběr platformních služeb v `AppServices`, `ReleaseOs`,
`VelopackInstallation`, `AppDataPaths`, `build/FFmpeg.targets`, skripty vydání), který se na Linuxu otestovat nedá.

## Rozsah
- Na Macu s Apple Silicon na aktuálním `feature/linux-support`: `dotnet build` (0 varování) a celé `dotnet test`, včetně UI
  snímků sady macOS, rozvržení San Francisco, FFmpeg, E2E a Pester (podle `docs/prerequisites.md`).
- Zvlášť body převzaté z linuxových úkolů (doplňují je ty úkoly při uzavírání, „→ přesunuto do T-278“).
- Native AOT `dotnet publish src/LayerPeek.App -c Release -r osx-arm64`, `pwsh scripts/aot-smoke.ps1 -Runtime osx-arm64`.
- `caffeinate -d -u -i pwsh tools/macos-verify.ps1 -Preset release` (automatické kontroly) a krátká ruční kontrola aplikace
  proti simulátoru (menu bar, nastavení, hesla v Keychain, notifikace, kamera).
- Každá chyba = nový úkol (opraví se v `feature/linux-support` před sloučením).

## Body převzaté z linuxových úkolů
- [ ] **T-255** (krit. „`ThirdPartyLicensesTests` projde na Linuxu i na Windows a macOS“, část macOS): `dotnet test --project tests/LayerPeek.App.Tests -- --filter-class
      "*ThirdPartyLicensesTests"` projde (záznamy `linux-x64` se na macOS párují podle názvu jako `win-arm64`).
- [ ] **T-255** (krit. „Windows a macOS cesty beze změny (stávající testy procházejí)“): na macOS
      `dotnet test --project tests/LayerPeek.Core.Tests -- --filter-class "*AppDataPathsTests" --filter-class
      "*CameraRecordingFoldersTests" --filter-class "*FilePrinterImageStoreTests"` a `dotnet test --project
      tests/LayerPeek.App.Tests -- --filter-class "*AppEnvironmentTests"` projdou; aplikace po aktualizaci najde dosavadní `settings.json` v `~/Library/Application Support/LayerPeek`.
- [ ] **T-260** (volba X11 a obrázky v menu jen na Linuxu; změny sdílené s macOS): na macOS záložka Obecné okna Nastavení
      nemá volbu „Use X11“ a vypadá jako dosud (`SettingsWindowLayoutTests`, referenční snímky beze změny), uložený
      `settings.json` neobsahuje `useX11`; obrázky tiskáren v menu menu baru jako dosud (T-116; `TrayMenuOptions.ForCurrentPlatform` má nově `PrinterIcons = true` bez
      podmínky OS); `ThirdPartyLicensesTests` projde (nové položky NWayland a `Avalonia.Wayland`).
- [ ] **T-261** (kontroly jediné instance sdílené s Linuxem: `UnixEntry.FromStatMode`, `UnixCredentials.ForCurrentPlatform`):
      na macOS `dotnet test --project tests/LayerPeek.App.Tests -- --filter-class "*UnixSocketInstanceTransportTests"
      --filter-class "*SecondProcessTests"` projde (test druhého procesu se jmenuje nově
      `SecondStartOfTheMacOrLinuxAppForwardsActivateAndExitsWithZero`); druhý start nainstalované aplikace ji aktivuje.
- [ ] **T-257** (`PasswordPolicy` má nově rovnost podle hodnot a `IsMemoryOnly`; sdílené testy `AppServicesTests`): na macOS
      `dotnet test --project tests/LayerPeek.App.Tests -- --filter-class "*AppServicesTests" --filter-class
      "*LinuxSecretStoreTests" --filter-class "*SecretServiceCryptoTests"` projde; v Nastavení se pod heslem ukazuje dosavadní
      nápověda (ne text o klíčence) a heslo se uloží do Keychainu jako dosud.
- [ ] **T-258** (`IUserNotificationCenter` má nově vlastnost `System` s výchozí hodnotou macOS; `UserNotificationService`
      rozlišuje hlášky podle ní): na macOS `dotnet test --project tests/LayerPeek.App.Tests -- --filter-class
      "*UserNotificationServiceTests" --filter-class "*MacNotification*" --filter-class "*AppServicesTests"` projde
      a E2E test notifikací (`MacNotificationsE2ETests`) vidí v logu dosavadní „… are allowed in macOS.“ a „was handed to
      macOS“; notifikace na Macu se chovají jako dosud.

## Akceptační kritéria
- [ ] `dotnet build` bez chyb a varování a celé `dotnet test` bez selhání na Macu (commit větve zapsaný v poznámkách)
- [ ] AOT publish `osx-arm64` a `aot-smoke.ps1 -Runtime osx-arm64` projdou
- [ ] `tools/macos-verify.ps1 -Preset release` bez `FAIL` (zpráva v `artifacts/verify/<čas>/`)
- [ ] Všechny body převzaté z linuxových úkolů odškrtnuté
- [ ] Ruční kontrola aplikace proti simulátoru bez regrese; nalezené chyby mají vlastní úkoly

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
(vyplní agent po dokončení)
