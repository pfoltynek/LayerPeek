---
id: T-258
title: Linux – úložiště tajných údajů (Secret Service / klíčenka sezení)
status: todo
owner: core-dev
priority: P2
platform: linux
depends_on: [T-253]
---

## Cíl
Implementace `ISecretStore` pro Linux, aby se hesla a API klíče tiskáren ukládaly bezpečně jako na Windows (Credential
Manager, T-002) a macOS (Keychain, T-021). Dnes Linux dostane `UnsupportedSecretStore`
(`src/LayerPeek.App/Composition/AppServices.cs:1253-1259`) – hesla nejdou uložit a `PasswordPolicy` je hlásí jako
nepodporovaná.

## Rozsah
- Nová třída v `src/LayerPeek.App/Platform/Linux/` (nová složka, `[SupportedOSPlatform("linux")]`, `internal sealed`).
- Kontrakt zrcadlí `WindowsCredentialSecretStore` a `KeychainSecretStore`: striktní UTF-8, chyby argumentů hned, chyby
  OS jako `SecretStoreException` bez tajného údaje, chybějící položka `null`/`false`, `SetAsync` vytvoří nebo přepíše,
  **klíče nerozlišují velikost písmen** (jednotná normalizace jako v T-021), maximální délka do `PasswordPolicy`.
- Atributy položky: služba = prefix aplikace, účet = klíč; popisek viditelný v Seahorse / KWalletManager (anglicky,
  „LayerPeek – <tiskárna>“ – text popisku potvrdit v otázce 3).
- Volání mimo UI vlákno (odemčení klíčenky může zobrazit systémový dialog a čekat).
- Chování bez služby Secret Service (minimální WM, sezení bez D-Bus, zamčená klíčenka a zrušený dialog) – otázka 2.
- Testovací režim (T-044): `TestModeSecretStore` v paměti nebo testovací kolekce – nikdy klíčenka uživatele (`AppServices`
  dnes testovací prefix řeší jen pro Windows, řádek 1247).
- Testy: kontraktové testy `ISecretStore` (sdílené s ostatními implementacemi, pokud existují) proti skutečné službě jen
  s explicitním přepínačem (CI bez D-Bus je přeskočí), jinak proti falešnému D-Bus / falešné knihovně.
- Licence a AOT nové závislosti (pokud nějaká) ověřit a zapsat do poznámek; `ThirdPartyLicenses` doplnit.

## Akceptační kritéria
- [ ] Na Linuxu s GNOME Keyring i KWallet (Secret Service API) jde heslo tiskárny uložit, přečíst, přepsat a smazat;
      přežije restart aplikace i odhlášení
- [ ] Bez dostupné služby se aplikace chová podle rozhodnutí (otázka 2) a nespadne
- [ ] Testy i testovací režim nikdy nezapíšou do klíčenky uživatele
- [ ] Žádný tajný údaj v logu ani ve výjimce (test)
- [ ] Licence a AOT kompatibilita použitých knihoven ověřené a zapsané v poznámkách; publish bez varování trimu/AOT
- [ ] `docs/architecture.md` – řádek „Tajné údaje“ doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Technologie** (blokuje úkol). Možnosti:
   (a) Secret Service API (https://specifications.freedesktop.org/secret-service-spec/latest/) přímo přes D-Bus
       s `Tmds.DBus.Protocol` (MIT, už tranzitivně přes `Avalonia.FreeDesktop` 12.1.6 ve verzi 0.94.1; nutno ověřit AOT/trim
       – protokolová knihovna bez reflexe – a zda ji smíme referencovat přímo v centrální správě balíčků); plaintext nebo
       šifrovaná relace `dh-ietf1024-sha256-aes128-cbc-pkcs7`;
   (b) `libsecret-1.so.0` přes `[LibraryImport]` (LGPL-2.1+, dynamické linkování kompatibilní s GPL-3.0; navíc závisí na
       GLib, systémová knihovna musí být nainstalovaná);
   (c) kombinace KWallet D-Bus API pro KDE + (a) pro ostatní.
   **Doporučení:** (a) s šifrovanou relací, pokud ověření AOT `Tmds.DBus.Protocol` projde – žádná nová nativní závislost
   a KWallet 6 / GNOME Keyring / KeePassXC Secret Service API poskytují. Stejnou knihovnu D-Bus by pak použily T-259 a
   T-261 (jedno rozhodnutí pro všechny tři úkoly).
2. **Bez služby Secret Service** – (a) jako dnes: hesla nedostupná, v Nastavení vysvětlující text (nový lokalizovaný
   řetězec ve všech jazycích); (b) náhradní šifrovaný soubor (klíč by ležel vedle dat – malý přínos, CLAUDE.md zakazuje
   tajné údaje v čitelném nastavení); (c) heslo jen v paměti po dobu běhu. **Doporučení:** (a).
3. **Popisek položky v klíčence** – navrhovaný anglický „LayerPeek – <název tiskárny>“, nebo lokalizovaný? **Doporučení:**
   anglický, stejný jako na ostatních OS (zkontrolovat, co dnes zapisují Credential Manager / Keychain).

## Poznámky k implementaci
(vyplní agent po dokončení)
