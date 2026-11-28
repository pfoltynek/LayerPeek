---
id: T-260
title: Linux – pomocná okna a okno kamery (popředí, monitory, vždy navrchu, celá obrazovka, DPI, otevírání odkazů)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-256]
---

## Cíl
Pomocná okna (Nastavení, Diagnostika, O aplikaci, licence) a okno kamery se na Linuxu chovají podle stejného kontraktu
jako na Windows a macOS, nebo je odchylka zdokumentovaná. Na Waylandu (i přes XWayland) jsou některé operace omezené
(aplikace nesmí sama ukrást fokus ani znát/nastavit absolutní pozici okna).

## Rozsah
- Vytažení okna do popředí z menu a při druhém startu (`WindowActivator`, Windows `ForegroundRaiser` T-119, macOS
  `MacAppActivation`): na X11 `_NET_ACTIVE_WINDOW`, na Waylandu `xdg-activation` (token z SNI aktivace) – co z toho dá
  Avalonia; zapsat chování podle prostředí.
- `IWindowShell`, `IAppPresence`, `IWindowCloaking`, `TrayIconPromotion`, jump list, AppUserModelID – na Linuxu „žádná“
  implementace (ověřit, že se nic nevolá a nic nepadá).
- Okno kamery: identifikace monitorů (`ScreenCatalog` – Windows `monitorDevicePath` + EDID, macOS UUID displeje; Linux:
  název výstupu z Avalonie / XRandR, otázka 1), uložení pozice a monitoru (T-035), `Topmost` (T-037), celá obrazovka,
  malý náhled (`CameraWindow.Mini`), editor výřezu detekce (`DetectionRegionEditor`), překryv rozložení
  (`CameraLayoutOverlay`). Pozastavení při zakrytí řeší T-261.
- Systémové DPI a škálování (zlomkové škálování 125 % / 150 % na X11 i Waylandu, `Scaling` z Avalonie).
- Otevírání webu, složek a souborů: `ProcessUrlLauncher` už má větev `UrlLaunchPlatform.Linux` – ověřit `xdg-open`
  (nebo `gio open`) včetně bezpečnostních pravidel `PrinterWebAddress.IsSafeToLaunch` a toho, že se tajné údaje nedostanou
  do příkazové řádky; `FolderLauncher`, `RecordingFileLauncher`.
- Dialogy souborů (`IRecordingFilePicker`, export timelapse): portál `org.freedesktop.portal.FileChooser` vs. vlastní
  dialog Avalonie – co Avalonia použije a zda filtr přípon funguje (obdoba T-243).
- Klávesové zkratky (Ctrl+…), `MenuAccessKeys` v oknech.

## Akceptační kritéria
- [ ] Tabulka chování (operace × X11 / Wayland přes XWayland × prostředí z T-256) v poznámkách
- [ ] Okno otevřené z menu se dostane do popředí, nebo alespoň na pracovní plochu s upozorněním prostředí (podle možností
      Waylandu, zdokumentováno)
- [ ] Okno kamery si pamatuje monitor a velikost; „vždy navrchu“ a celá obrazovka fungují na X11, na Waylandu podle
      možností (zdokumentováno)
- [ ] Otevření webu tiskárny, složky logů a nahrávky funguje přes výchozí aplikace prostředí
- [ ] Testy pro linuxové větve (`ScreenCatalog`, launcher), bez reflexe
- [ ] `docs/architecture.md` – řádky „Vytažení okna do popředí“ a „Okno kamery – monitor…“ doplněny o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Identifikace monitoru na Linuxu** – (a) název výstupu (např. `DP-1`, stabilní na stroji, mění se při přepojení
   kabelu); (b) EDID (výrobce + model + sériové číslo) přes XRandR / `/sys/class/drm/*/edid` (stabilní, víc kódu); (c) jen
   primární monitor, bez pamatování. **Doporučení:** (b), náhradně (a).
2. **Omezení Waylandu** – smí MVP na Waylandu mít bez pozice okna kamery na konkrétním monitoru a bez „vždy navrchu“
   (s poznámkou v příručce), nebo se má aplikace na Waylandu vždy spouštět přes XWayland (`DISPLAY`)? Souvisí s T-256
   otázkou 4. **Doporučení:** XWayland pro MVP, odchylky zapsat do příručky.

## Poznámky k implementaci
(vyplní agent po dokončení)
