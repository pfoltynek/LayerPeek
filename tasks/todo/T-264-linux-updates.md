---
id: T-264
title: Linux – kontrola a instalace aktualizací (`ReleaseOs.Linux`, `SHA256SUMS-linux.txt`, Velopack AppImage, kanály balíčků)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254 – AppImage přes Velopack s automatickými aktualizacemi jako na Windows /
> macOS; `.deb`, `.rpm`, AUR a Flathub jsou další kanály. Navazuje na T-058 (kontrola aktualizací), T-113 (oddělené
> vydání OS pod jednou verzí), T-181 (podepsaný feed).

## Cíl
Aplikace na Linuxu rozpozná, jak byla nainstalovaná: v AppImage od Velopacku stáhne a nainstaluje aktualizaci
z podepsaného feedu `releases.linux-x64.json` / `releases.linux-arm64.json` (T-181); v ostatních kanálech se chová podle
rozhodnutí uživatele (otázka 1). Vydání se počítá pro Linux, až když má `SHA256SUMS-linux.txt`.

## Rozsah
- **`Updates/ReleaseOs.cs`:** hodnota `Linux`, `Current` pro `OperatingSystem.IsLinux()`, `ChecksumFileName` =
  `SHA256SUMS-linux.txt` (shodně se `Get-ChecksumFileName` v `scripts/ReleaseTools`, úpravu skriptů dělá T-266);
  testy `GitHubReleaseChecker` s vydáním bez / s linuxovým souborem.
- **Kanál distribuce:** nová čistá funkce (testovatelná) z prostředí procesu: AppImage od Velopacku (proměnná `APPIMAGE`
  + značky Velopacku – ověřit, co Velopack na Linuxu vytváří; `VelopackInstallation.IsInstalledOnThisOs` dnes jen
  Windows / macOS), Flatpak (`FLATPAK_ID`), balíček deb/rpm/AUR (cesta `/usr/lib/layerpeek/` nebo značkový soubor
  z balíčku, T-267), jinak „rozbalený archiv / vývoj“. Zapsat do logu a do Diagnostiky (informace pro podporu).
- **Velopack AppImage:** `Installer/VelopackStartup.cs` a `VelopackInstallation.cs` pro Linux; `VelopackApp.Run()` jako
  první v `Main`; `AppUpdates` / `VelopackUpdateEngine` přes `SignedUpdateSource` (feed RID `linux-x64` / `linux-arm64`).
  Podle dokumentace Velopacku (https://docs.velopack.io/packaging/operating-systems/linux) se aktualizace stáhne do
  `/var/tmp` a soubor `.AppImage` se nahradí; v privilegované složce se Velopack zeptá na sudo přes `pkexec`. Restart po
  aktualizaci a proměnné prostředí (testovací režim jako na macOS) ověřit.
- **Ostatní kanály (otázka 1):** deb/rpm/AUR/Flathub aktualizuje správce balíčků; aplikace buď jen upozorní na novou
  verzi (`GitHubReleaseChecker` s odkazem na stránku vydání / pokyn „aktualizujte přes správce balíčků“), nebo kontrolu
  vypne. Flathub zakazuje vlastní stahování a instalaci aktualizací mimo Flatpak (ověřit v pravidlech Flathubu,
  https://docs.flathub.org/docs/for-app-authors/requirements).
- **Testy:** `ReleaseOs`, rozpoznání kanálu (tabulka prostředí), výběr zdroje aktualizací; E2E aktualizace AppImage
  z lokálního testovacího feedu (obdoba `MacUpdateE2ETests`) – jen na Linuxu s `vpk`, jinak skip.
- **Dokumentace:** `docs/architecture.md` (Kontrola aktualizací – Linux), `docs/velopack.md` (Linux).

## Akceptační kritéria
- [ ] `ReleaseOs.Linux` a `SHA256SUMS-linux.txt`; vydání bez linuxového souboru se na Linuxu nenabídne (test)
- [ ] Rozpoznání kanálu (AppImage Velopack, Flatpak, balíček, archiv) s testy, zobrazené v Diagnostice a v logu
- [ ] AppImage: aktualizace z podepsaného lokálního testovacího feedu se stáhne, ověří podpis, nahradí `.AppImage`
      a aplikace se znovu spustí (E2E na Linuxu nebo ručně → T-270)
- [ ] Ostatní kanály podle odpovědi na otázku 1 (test)
- [ ] `docs/architecture.md` a `docs/velopack.md` aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Aktualizace mimo AppImage:** u deb/rpm/AUR (a) jen upozornit na novou verzi s pokynem pro správce balíčků,
   (b) kontrolu vypnout? U Flathubu (a) jen upozornit (pokud to pravidla Flathubu dovolí), (b) vypnout (aktualizuje
   Flatpak / obchod)?
2. **Kontrolní součty pro obě architektury** v jednom `SHA256SUMS-linux.txt` (jako Windows x64 + ARM64), nebo soubor na
   RID? Vydání pro Linux se počítá až s oběma architekturami?

## Poznámky k implementaci
(vyplní agent po dokončení)
