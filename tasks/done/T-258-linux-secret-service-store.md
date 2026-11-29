---
id: T-258
title: Linux – úložiště tajných údajů (Secret Service / klíčenka sezení)
status: done
owner: core-dev
priority: P2
platform: linux
depends_on: [T-253]
---

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 1):** Secret Service API přímo přes D-Bus s knihovnou
> `Tmds.DBus.Protocol` (MIT); AOT/trim kompatibilitu a přímou referenci (centrální správa balíčků) je nutné ověřit. Stejná
> knihovna D-Bus platí pro T-259 a T-261.

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 2, upřesněno týž den):** bez služby Secret Service se heslo drží
> **jen v paměti** po dobu běhu aplikace (po každém spuštění se zadá znovu) a okno Nastavení vysvětlí proč a poradí, jak
> klíčenku doinstalovat (GNOME Keyring, KWallet, KeePassXC). Nikdy nic na disk: žádný soubor, ani šifrovaný, ani .NET
> User Secrets nebo Data Protection API (na Linuxu bez klíčenky ukládají klíč nechráněný vedle dat).

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 3):** popisek položky v klíčence „LayerPeek – <tiskárna>“ jako na
> ostatních OS.

> **Rozhodnutí uživatele 2026-11-28 (T-258 otázka 1 architekta, KWallet):** bez nativního rozhraní KWallet
> (`org.kde.KWallet`), jen Secret Service. Po vypuštění Ubuntu 22.04 (T-253) je otázka KDE Frameworks ≥ 5.97 převážně
> bezpředmětná (Kubuntu 24.04 má Frameworks 5.115); ověřit v tomto úkolu, že Secret Service přes KWallet funguje na
> Kubuntu 24.04 i na Plasma 6.

> **Rozhodnutí uživatele 2026-11-29 (popisek):** popisek položky je `LayerPeek/printer/<id>` – stejně jako název položky
> na Windows (ve Windows ani v Keychainu se název tiskárny nepoužívá a `ISecretStore` ho nedostává).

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
- Knihovna: `Tmds.DBus.Protocol` jako přímá `PackageReference` (verze v `Directory.Packages.props`, shodná s verzí
  tranzitivní z `Avalonia.FreeDesktop`, dnes 0.94.1, aby v grafu nebyly dvě); ověřit AOT/trim (publish bez varování) a
  licenci MIT, zapsat do poznámek a `ThirdPartyLicenses`. Sdílená vrstva pro připojení k session bus v
  `Platform/Linux/` (použijí ji T-259 a T-261).
- Šifrovaná relace Secret Service `dh-ietf1024-sha256-aes128-cbc-pkcs7` (plaintext jen pokud ji služba nepodporuje –
  zapsat do logu bez údajů); protokol: https://specifications.freedesktop.org/secret-service-spec/latest/.
- Atributy položky: služba = prefix aplikace, účet = klíč; popisek „LayerPeek – <tiskárna>“ jako na ostatních OS
  (zkontrolovat přesný text v `WindowsCredentialSecretStore` / `KeychainSecretStore` a sjednotit).
- Volání mimo UI vlákno (odemčení klíčenky může zobrazit systémový dialog a čekat).
- Bez služby Secret Service (minimální WM, sezení bez D-Bus): záložní úložiště jen v paměti procesu (hesla platí do
  ukončení aplikace), v okně Nastavení vysvětlující text a výzva k zadání hesla po spuštění (nové lokalizované řetězce
  ve všech `Strings.*.resx`), aplikace běží dál. Nic se nezapisuje na disk. Zrušený dialog odemčení klíčenky (služba
  existuje): heslo pro tento pokus nedostupné, tiskárna hlásí problém, další pokus požádá o odemčení znovu (do paměti se
  nepřepíná).
- Testovací režim (T-044): `TestModeSecretStore` v paměti nebo testovací kolekce – nikdy klíčenka uživatele (`AppServices`
  dnes testovací prefix řeší jen pro Windows, řádek 1247).
- Testy: kontraktové testy `ISecretStore` (sdílené s ostatními implementacemi, pokud existují) proti skutečné službě jen
  s explicitním přepínačem (CI bez D-Bus je přeskočí), jinak proti falešnému D-Bus / falešné knihovně.

## Akceptační kritéria
- [x] Výsledek na každé distribuci a prostředí matice z T-270 (která služba poskytuje Secret Service, zda bez doinstalace)
      v tabulce v poznámkách – M5 KDE (CachyOS) v poznámkách; ostatní řádky → přesunuto do T-270
- [x] Secret Service přes KWallet funguje na Kubuntu 24.04 (Plasma 5.27, ověřená verze KDE Frameworks zapsaná) i na
      Plasma 6 (Debian stable nebo Arch/CachyOS) bez doinstalace dalších služeb – Plasma 6 (CachyOS, KWallet 6.32 /
      ksecretd) ověřena integračními testy; Kubuntu 24.04 → přesunuto do T-270
- [x] Na Linuxu s GNOME Keyring i KWallet (Secret Service API) jde heslo tiskárny uložit, přečíst, přepsat a smazat;
      přežije restart aplikace i odhlášení – uložit / přečíst / přepsat / smazat ověřeno na obou; přežití restartu
      a odhlášení v přihlašovací klíčence → přesunuto do T-270
- [x] Bez dostupné služby se heslo drží jen v paměti (po restartu aplikace se zadá znovu), nic se nezapíše na disk
      (test), okno Nastavení to vysvětlí ve všech jazycích a aplikace nespadne
- [x] Testy i testovací režim nikdy nezapíšou do klíčenky uživatele
- [x] Žádný tajný údaj v logu ani ve výjimce (test)
- [x] Licence (MIT) a AOT kompatibilita `Tmds.DBus.Protocol` ověřené a zapsané v poznámkách; publish bez varování
      trimu/AOT; jediná verze balíčku v grafu závislostí
- [x] `docs/architecture.md` – řádek „Tajné údaje“ doplněn o Linux
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28 a 2026-11-29, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
- **Třídy** (`src/LayerPeek.App/Platform/Linux/`):
  - `LinuxSecretStore` – `ISecretStore`: kontrakt jako Keychain (striktní UTF-8, max. 2560 bajtů, chyby argumentů hned,
    klíč velkými písmeny invariantně = `OrdinalIgnoreCase`, každé volání na thread poolu – dialog odemčení čeká na
    uživatele). Položka: popisek `LayerPeek/<klíč>`, atributy `xdg:schema` = `org.freedesktop.Secret.Generic` (jako
    `secret-tool`), `service` = `LayerPeek`, `account` = klíč. Bajty hesla se po použití nulují. Čistý spravovaný kód,
    testy běží na všech OS.
  - `SecretServiceClient` – Secret Service API přímo přes `Tmds.DBus.Protocol` (žádný libsecret): `OpenSession`,
    `ReadAlias("default")` (bez výchozí kolekce `CreateCollection` s dialogem), `Collection.SearchItems`,
    `Service.Unlock` (+ `Prompt.Prompt` a čekání na signál `Completed`; zavřený dialog = `SecretStoreException`),
    `Item.GetSecret`, `Collection.CreateItem(replace: true)`, `Item.Delete`. Jedno spojení, jedna relace, volání po
    jednom; ztracené spojení se při dalším volání naváže znovu. Chyby D-Bus → `SecretStoreException` se jménem chyby
    služby, nikdy s údajem.
  - `SecretServiceCrypto` – relace `dh-ietf1024-sha256-aes128-cbc-pkcs7`: DH ve 1024bitové skupině RFC 2409 (generátor
    2, soukromý klíč 1024 náhodných bitů), sdílené tajemství doplněné na 128 bajtů, HKDF-SHA256 bez soli a info → 16
    bajtů, AES-128-CBC s PKCS#7 a novým IV pro každé heslo (`System.Numerics.BigInteger`, `HKDF`, `Aes` – vše v .NET,
    AOT bez varování). Klíč ověřen proti nezávislé implementaci v Pythonu (test `TheKeyMatchesTheReferenceImplementation`).
    `plain` jen při `NotSupported` služby (varování v logu).
  - `MemorySecretStore` – bez služby: `ConcurrentDictionary` v paměti procesu, nic na disk.
- **Bez služby** (rozhodnutí 2026-11-28): při vytvoření úložiště se jednou zjistí, zda `org.freedesktop.secrets` někdo
  vlastní nebo ho sběrnice umí spustit (`ListNames` / `ListActivatableNames`); bez sběrnice nebo služby → jen paměť
  (varování v logu). Existující služba, která selže, nebo zavřený dialog = chyba volání, do paměti se nepřepíná.
  `PasswordPolicy.IsMemoryOnly` (čte se živě) → nápověda pod polem hesla `SettingsPasswordMemoryOnly` ve všech 8 jazycích
  („Neběží žádná klíčenka (Secret Service): heslo se pamatuje jen do ukončení LayerPeek. Pro uložení nainstalujte GNOME
  Keyring, KWallet nebo KeePassXC.“); nový stav testu rozvržení T-033 s nejdelším neúspěšným testem připojení (texty
  zkrácené, aby se vešly do dvou řádků; francouzština s nezlomitelnou mezerou před dvojtečkou). `PasswordPolicy` má
  rovnost podle hodnot (delegát není hodnota).
- **Testovací režim** dál `TestModeSecretStore` (Debug, `IsIsolated`) – nikdy klíčenka. Integrační testy
  `SecretServiceIntegrationTests` jen s `LAYERPEEK_SECRET_SERVICE_TESTS=1`, výchozí cíl je paměťová kolekce `session`
  GNOME Keyring (při odhlášení zmizí); jiný cíl `LAYERPEEK_SECRET_SERVICE_TEST_DESTINATION` /
  `LAYERPEEK_SECRET_SERVICE_TEST_ALIAS` jen se souhlasem majitele klíčenky.
- **Ověření na M5 KDE (CachyOS, KDE Plasma 6.8.3, 2026-11-29):**

  | Služba | Jméno na sběrnici | Kolekce | Výsledek |
  |---|---|---|---|
  | GNOME Keyring 51.1 (vlastní `org.freedesktop.secrets` na tomto stroji, nainstalovaný vedle KWallet) | `org.freedesktop.secrets` | `session` (paměťová) | uložit, přečíst (jiná velikost písmen klíče), přepsat, smazat, nejdelší heslo 2560 B; šifrovaná relace |
  | KWallet 6.32 (`ksecretd`, se souhlasem uživatele) | `org.kde.secretservicecompat` | `default` = `kdewallet` | totéž; šifrovaná relace; testovací položky po testu smazané (ověřeno výpisem peněženky) |
  | žádná (sběrnice bez adresářů služeb) | – | – | AOT aplikace: `No Secret Service (keyring) in this session; passwords are kept in memory only …`, běží dál |

  Výchozí kolekce na stroji: GNOME Keyring `login`, KWallet `kdewallet`. Uložení v přihlašovací klíčence, restart,
  odhlášení, Seahorse / KWalletManager a ostatní řádky matice → T-270 (uživatel ruční test teď odmítl).
- **Licence a AOT:** `Tmds.DBus.Protocol` 0.94.1 – MIT (nuspec, repozitář tmds/Tmds.DBus), přímá reference už z T-256,
  v grafu jediná verze 0.94.1 (`dotnet list package --include-transitive`), položka v `ThirdPartyLicenses` existuje.
  `dotnet publish -r linux-x64 -c Release`: 0 varování.
- **Testy:** `SecretServiceCryptoTests` (referenční vektor, výměna oběma směry, neplatný klíč služby, IV),
  `LinuxSecretStoreTests` (popisek a atributy, velikost písmen, limity a UTF-8 bez údaje ve výjimce, neplatné UTF-8
  z klíčenky, selhání služby bez přepnutí do paměti, režim jen v paměti bez volání služby a bez údaje v logu, nový start
  nic nemá, `PasswordPolicy`, zrušení), `SecretServiceIntegrationTests` (skutečná služba, jen s přepínačem),
  `SettingsWindowLayoutTests` (nový stav), `AppServicesTests` (Linux → `LinuxSecretStore`, hesla podporovaná).
- **Build a testy:** hostitel CachyOS i kontejner Ubuntu 24.04 (bez sběrnice sezení → režim jen v paměti) – `dotnet build`
  0 chyb / 0 varování, `dotnet test` 11 758 celkem, 10 710 prošlo, 0 selhalo, 1 048 přeskočeno.
