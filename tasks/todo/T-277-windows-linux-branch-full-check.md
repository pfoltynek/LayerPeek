---
id: T-277
title: Windows – plná kontrola větve `feature/linux-support` před sloučením do develop
status: todo
owner: qa-reviewer
priority: P2
platform: windows
depends_on: []
---

> **Rozhodnutí uživatele 2026-11-28:** místo přesouvání jednotlivých bodů do uzavřeného sběrného úkolu T-125 vzniknou
> nové úkoly s plnou kontrolou na Windows (tento) a na macOS (T-278) na konci implementace linuxové větve. Uzavřené
> úkoly se znovu neotevírají.

> **Kdy:** až budou ostatní úkoly linuxové série (T-254 až T-270, T-274 až T-276, T-279 až T-284) hotové, těsně před sloučením `feature/linux-support` do `develop` (po posledním
> sloučení `develop` do větve). `depends_on` je prázdné, protože žádný úkol `windows` nesmí záviset na úkolu `linux`
> (pravidlo v CLAUDE.md); pořadí hlídá tato poznámka.

## Cíl
Na konci implementace portu na Linux (T-254 až T-270 a T-274 až T-284 v integrační větvi `feature/linux-support`) a **před jejím
sloučením do `develop`** ověřit, že port nic nerozbil na Windows (`win-x64`, `win-arm64` jen build): celá kontrola jako před vydáním. Port mění sdílený kód
(např. `ThirdPartyLicenses` a jeho testy v T-255, výběr platformních služeb v `AppServices`, `ReleaseOs`,
`VelopackInstallation`, `AppDataPaths`, `build/FFmpeg.targets`, skripty vydání), který se na Linuxu otestovat nedá.

## Rozsah
- Na Windows x64 na aktuálním `feature/linux-support`: `dotnet build` (0 varování) a celé `dotnet test`, včetně UI snímků
  sady Windows, FFmpeg, E2E a Pester (podle `docs/prerequisites.md`).
- Zvlášť body převzaté z linuxových úkolů (doplňují je ty úkoly při uzavírání, „→ přesunuto do T-277“).
- Native AOT `dotnet publish src/LayerPeek.App -c Release -r win-x64` a `-r win-arm64`, `pwsh scripts/aot-smoke.ps1
  -Runtime win-x64`.
- `tools/windows-verify.ps1 -Preset release` (automatické kontroly) a krátká ruční kontrola aplikace proti simulátoru
  (tray, nastavení, hesla v Credential Manageru, notifikace, kamera).
- Každá chyba = nový úkol (opraví se v `feature/linux-support` před sloučením).

## Body převzaté z linuxových úkolů
- [ ] **T-255** (krit. „`ThirdPartyLicensesTests` projde na Linuxu i na Windows a macOS“, část Windows; krit.
      „`dotnet build` a `dotnet test` na Windows bez chyb a varování“): `dotnet test --project tests/LayerPeek.App.Tests
      -- --filter-class "*ThirdPartyLicensesTests"` projde (záznamy `Microsoft.AspNetCore.App.Runtime.linux-x64`
      a `runtime.linux-x64.Microsoft.DotNet.ILCompiler` se na Windows párují podle názvu jako `win-arm64`).
- [ ] **T-255** (krit. „Windows a macOS cesty beze změny (stávající testy procházejí)“): na Windows
      `dotnet test --project tests/LayerPeek.Core.Tests -- --filter-class "*AppDataPathsTests" --filter-class
      "*CameraRecordingFoldersTests" --filter-class "*FilePrinterImageStoreTests"` a `dotnet test --project
      tests/LayerPeek.App.Tests -- --filter-class "*AppEnvironmentTests"` projdou; aplikace po aktualizaci najde dosavadní `settings.json` v `%APPDATA%\\LayerPeek` (nastavení i tiskárny zůstanou).
- [ ] **T-260** (volba X11 a obrázky v menu jen na Linuxu; změny sdílené s Windows): na Windows záložka Obecné okna Nastavení
      nemá volbu „Use X11“ a vypadá jako dosud (`SettingsWindowLayoutTests`, referenční snímky beze změny), uložený
      `settings.json` neobsahuje `useX11`; obrázky tiskáren v menu oznamovací oblasti jako dosud (T-039; `TrayMenuOptions.ForCurrentPlatform` má nově `PrinterIcons = true` bez
      podmínky OS); `ThirdPartyLicensesTests` projde (nové položky NWayland a `Avalonia.Wayland`).
- [ ] **T-261** (testy jediné instance s anotacemi pro Unix): na Windows `dotnet test --project tests/LayerPeek.App.Tests --
      --filter-class "*UnixSocketInstanceTransportTests" --filter-class "*SecondProcessTests"` projde (testy skutečných
      kontrol Unixu se přeskočí, Windows transport beze změny).
- [ ] **T-257** (`PasswordPolicy` má nově rovnost podle hodnot a `IsMemoryOnly`; sdílené testy `AppServicesTests`): na
      Windows `dotnet test --project tests/LayerPeek.App.Tests -- --filter-class "*AppServicesTests" --filter-class
      "*LinuxSecretStoreTests" --filter-class "*SecretServiceCryptoTests"` projde; v Nastavení se pod heslem ukazuje
      dosavadní nápověda a heslo se uloží do Credential Manageru jako dosud.
- [ ] **T-258** (sdílené `AppServicesTests` a `UserNotificationService`): na Windows `dotnet test --project
      tests/LayerPeek.App.Tests -- --filter-class "*AppServicesTests" --filter-class "*LinuxNotificationCenterTests"`
      projde; toasty se chovají jako dosud.
- [ ] **T-284** (krit. „`test-vms.ps1 build -Row W1` projde, testy bez selhání“; rozhodnutí uživatele 2026-12-01): ve VM
      W1 na Linuxu (Incus) měl `dotnet test` ve třech bězích vždy 1–2 jiná selhání časově citlivých testů (Pester
      `scripts/ReleaseTools/ReleaseWinget.Tests.ps1` přes limit 5 min, sám 5 s; `SimulatedCameraTests.LiveLoopPlaysSmoothlyAcrossLoopBoundaries`;
      `SettingsWindowLayoutTests.GeneralTabWithTheTestNotificationFitsInEveryLanguage(fr)`;
      `LogindMonitorTests.WithoutLogindTheScreenStaysVisibleWithOneLineInTheLog` přes limit 10 s), `windows-verify.ps1`
      v téže VM prošel bez selhání. Na skutečném Windows ověřit, zda tyto testy kolísají i tam (celé `dotnet test` třikrát);
      pokud ano, nový úkol na jejich opravu. Výsledky v `docs/test-vms.md`, „Zkouška W1 2026-12-01“.

## Akceptační kritéria
- [ ] `dotnet build` bez chyb a varování a celé `dotnet test` bez selhání na Windows x64 (commit větve zapsaný v poznámkách)
- [ ] AOT publish `win-x64` a `win-arm64` a `aot-smoke.ps1 -Runtime win-x64` projdou
- [ ] `tools/windows-verify.ps1 -Preset release` bez `FAIL` (zpráva v `artifacts/verify/<čas>/`)
- [ ] Všechny body převzaté z linuxových úkolů odškrtnuté
- [ ] Ruční kontrola aplikace proti simulátoru bez regrese; nalezené chyby mají vlastní úkoly

## Otevřené otázky
- (žádné)

## Poznámky k implementaci
(vyplní agent po dokončení)
