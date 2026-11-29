---
id: T-257
title: Linux – úložiště hesel v Secret Service (GNOME Keyring, KWallet, KeePassXC; portál ve Flatpaku)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-254, T-255]
---

> Plán a rozhodnutí uživatele 2026-11-29: T-254. Systémy bez Secret Service se nepodporují: aplikace běží, ale hesla
> neuloží (dnešní `UnsupportedSecretStore`). Protějšky: `WindowsCredentialSecretStore` (T-002), `KeychainSecretStore`
> (T-021).

## Cíl
Na Linuxu ukládá `ISecretStore` hesla PrusaLink do úložiště podle specifikace freedesktop Secret Service
(https://specifications.freedesktop.org/secret-service-spec/latest/), které poskytuje GNOME Keyring, KWallet
(od KDE Frameworks 5.97 / Plasma 6 s rozhraním Secret Service), KeePassXC a další. Bez služby aplikace běží dál
a uživatel dostane srozumitelnou informaci, proč heslo nejde uložit.

## Rozsah
- **Implementace v App** (`src/LayerPeek.App/Platform/Linux/`), registrace v `Composition/AppServices.CreateSecretStore`
  (dnes `UnsupportedSecretStore` pro „ostatní OS“, ~ř. 1250). Atributy položek po vzoru Keychainu: služba
  `LayerPeek`, účet podle id tiskárny (shodné klíče s `ISecretStore` v Core), štítek čitelný pro uživatele
  („LayerPeek – <název tiskárny>“), kolekce `default` (alias), bez vlastní kolekce.
- **Cesta k API (otázka 1):** (a) **libsecret** (`libsecret-1.so.0`, LGPL-2.1-or-later – kompatibilní s GPL-3.0, dynamicky
  přes `[LibraryImport]`, funkce `secret_password_store_sync` / `_lookup_sync` / `_clear_sync` se `SecretSchema`);
  ve Flatpaku libsecret ≥ 0.20 sám použije portál `org.freedesktop.portal.Secret` (souborový backend v sandboxu);
  (b) přímo Secret Service přes D-Bus (knihovna podle T-254 otázka 1; vyjednání relace `plain` nebo `dh-ietf1024-sha256_aes128-cbc-pkcs7`,
  ve Flatpaku by se portál musel řešit zvlášť). Varianta (a) přidá běhovou závislost `libsecret-1-0` (balíčky T-267,
  Flatpak runtime ji obsahuje).
- **Zamčená kolekce / odepřené odemknutí:** GNOME Keyring i KWallet mohou zobrazit vlastní dialog odemknutí; volání
  neblokuje UI vlákno (async, `CancellationToken`, časový limit) a odmítnutí = stav „heslo nedostupné“, ne pád.
- **Chybějící služba:** detekce (D-Bus jméno `org.freedesktop.secrets` neexistuje / libsecret nenalezen) → stávající
  chování `UnsupportedSecretStore` plus srozumitelná hláška v Nastavení u pole hesla (nový lokalizovaný text ve všech
  8 `Strings.*.resx`, odkaz na příručku); text a místo hlášky otázka 2.
- **Testovací režim (T-044 / T-067):** na Linuxu `TestModeSecretStore` v paměti jako na macOS; testy proti skutečné
  službě jen s izolovanou relací (`dbus-run-session` + `gnome-keyring-daemon --unlock` s dočasným `XDG_DATA_HOME`,
  úklid i po pádu – zásada „testy po sobě nic nenechají“), jinak se přeskočí se `SkipReason`.
- **Bezpečnost:** heslo nikdy do logu; buffery s heslem po použití vynulovat, pokud to API dovolí (`secret_password_free`).
- **Licence:** libsecret do `ThirdPartyLicenses` jen pokud se přibaluje (systémová knihovna se nepřibaluje – zapsat do
  poznámek). Kompatibilita s Native AOT: `[LibraryImport]` bez reflexe.
- **Dokumentace:** `docs/architecture.md` (řádek Tajné údaje pro Linux), `docs/prerequisites.md` (balíčky pro testy:
  `gnome-keyring`, `libsecret-1-0`, `dbus`).

## Akceptační kritéria
- [ ] Heslo tiskárny se uloží, načte a smaže přes Secret Service (GNOME Keyring na Ubuntu 24.04 GNOME, KWallet na
      Debian 13 KDE) a po restartu aplikace se načte (ruční část → přesunuto do T-270, pokud agent nemá plochu)
- [ ] Bez služby Secret Service aplikace běží, sleduje tiskárny bez hesla a Nastavení ukáže hlášku podle otázky 2
- [ ] Zamčená kolekce / zrušené odemknutí nezablokuje UI a nespadne (test s falešnou implementací)
- [ ] Integrační testy proti izolované relaci `gnome-keyring-daemon` (nebo skip), po sobě nic nenechají
- [ ] Nový text ve všech 8 jazycích, `docs/architecture.md` a `docs/prerequisites.md` aktuální
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **libsecret přes `[LibraryImport]` (a), nebo vlastní klient Secret Service přes D-Bus (b)?** (b) závisí na volbě
   knihovny D-Bus v T-254 otázka 1.
2. **Hláška při chybějícím Secret Service:** jen u pole hesla v Nastavení, nebo i jednorázová notifikace / záznam
   v Diagnostice? Má odkazovat na příručku (návod na `gnome-keyring` / KWallet / KeePassXC)?
3. **Přechod ze stávajícího stavu:** dnes na Linuxu hesla nejdou uložit vůbec, migrace tedy není potřeba – potvrdit, že se
   nemá číst nic z `settings.json` ani z jiného úložiště.

## Poznámky k implementaci
(vyplní agent po dokončení)
