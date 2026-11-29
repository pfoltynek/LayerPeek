---
id: T-259
title: Linux – notifikace (Desktop Notifications přes D-Bus)
status: done
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-256, T-258]
---

> **Rozhodnutí uživatele 2026-11-28 (T-259 otázka 1):** notifikace přes `org.freedesktop.Notifications` (bez portálu;
> Flatpak se nebalí, T-265). Knihovna D-Bus `Tmds.DBus.Protocol` podle T-258.

> **Rozhodnutí uživatele 2026-11-28 (T-259 otázka 2):** varování „notifikace jsou vypnuté“ a tlačítko „Otevřít nastavení
> systému“ se v okně Nastavení na Linuxu skrývají (stav nejde zjistit).

## Cíl
Notifikace o událostech tisku, vychladnutí, poplachu detekce chyb tisku a nové verzi musí fungovat i na Linuxu. Dnes
Linux dostane `NullNotificationService` (`AppServices.CreateNotificationService`, „on any other OS notifications are
silently not sent“) a žádné `ISystemNotificationSettings`.

## Rozsah
- Implementace `INotificationService` nad specifikací Desktop Notifications
  (https://specifications.freedesktop.org/notification-spec/latest/, `org.freedesktop.Notifications`: `Notify`,
  `CloseNotification`, signály `ActionInvoked`, `NotificationClosed`, `GetCapabilities`) v
  `src/LayerPeek.App/Platform/Linux/`.
- Funkční parita s T-010 / T-020 / T-154: klik na notifikaci (akce `default`) otevře web tiskárny přes stejný router jako
  toast; poplach detekce s obrázkem (hint `image-path` / `image-data`, podle `GetCapabilities` `body-images`) a tlačítkem
  „Falešný poplach“ (akce, jen když server hlásí `actions`); název aplikace a ikona (`app_name`, `app_icon` / `desktop-entry`
  hint – název `.desktop` souboru z T-265).
- Kliknutí na notifikaci, když aplikace mezitím skončila – Linux notifikaci po skončení procesu neaktivuje; zapsat chování.
- `ISystemNotificationSettings` na Linuxu: žádné (varování a tlačítko „Otevřít nastavení systému“ skryté); testovací
  notifikace z Nastavení (T-101) funguje.
- Testovací režim (T-044 / T-067): žádné skutečné notifikace kromě explicitního přepínače.
- Testy s falešným D-Bus serverem nebo abstrakcí nad voláním (bez skutečného sezení D-Bus v CI).
- Knihovna D-Bus a sdílené připojení ze T-258 (žádná další závislost).

## Akceptační kritéria
- [x] Varování „notifikace vypnuté“ se na Linuxu v Nastavení nezobrazuje (UI test)
- [x] Notifikace všech typů se na prostředích matice z T-270 zobrazí s textem v jazyce aplikace – M5 KDE (Plasma 6.8.3)
      ověřeno (zahájení a dokončení tisku, texty z `UserNotificationService`); všechny typy a ostatní prostředí →
      přesunuto do T-270
- [x] Klik na notifikaci otevře web tiskárny; tlačítko „Falešný poplach“ funguje tam, kde server akce podporuje, jinde se
      notifikace zobrazí bez tlačítka – klik ověřen uživatelem na Plasmě (router otevřel web tiskárny přes proxy, v testovacím
      režimu zapsaný do `opened-urls.txt`); tlačítko a server bez akcí testy `BuildCall` / `OnActionInvoked`; skutečný
      poplach s kamerou → přesunuto do T-270 (kamera až T-262)
- [x] Obrázek poplachu se zobrazí, kde to server podporuje; dočasné soubory se uklízejí (`AlarmNotificationImages`) –
      hint `image-path` ze souboru `AlarmNotificationImages` (test); zobrazení se skutečným poplachem → přesunuto do T-270
- [x] Bez serveru notifikací (`org.freedesktop.Notifications` nedostupné) aplikace běží dál, zapíše jeden řádek do logu
- [x] Testy pro linuxovou implementaci, bez reflexe (AOT)
- [x] `docs/architecture.md` – řádek „Notifikace“ doplněn o Linux
- [x] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
- (žádné – rozhodnuto 2026-11-28, viz rozhodnutí pod hlavičkou)

## Poznámky k implementaci
- **Návrh:** `Platform/Linux/LinuxNotificationCenter` implementuje `IUserNotificationCenter` (rozhraní centra notifikací
  z macOS, T-020) nad `org.freedesktop.Notifications` přes `Tmds.DBus.Protocol`; texty, zvuk, fronta, oprávnění
  a argumenty kliknutí (`ToastLaunchArgument`) tak přebírá beze změny `UserNotificationService` – stejné notifikace jako
  na macOS a Windows (tisk, vychladnutí, poplach detekce s obrázkem a tlačítkem „Falešný poplach“, nová verze, odmítnutá
  aktualizace, selhání nahrávání, export časosběru, testovací notifikace). Nová vlastnost `IUserNotificationCenter.System`
  (výchozí macOS) volí texty logu, takže hlášky macOS (a jejich E2E testy) zůstaly beze změny.
- **`Notify`:** `app_name` LayerPeek, `app_icon` prázdná a hint `desktop-entry` = `LayerPeek` (ikonu dodá desktopový
  soubor T-265, poznámka tam), `urgency` 1, zvuk `sound-name` = `message-new-instant` / `suppress-sound`, obrázek
  poplachu `image-path` (file URI souboru z `AlarmNotificationImages`; server ho čte sám, složka drží jen poslední snímky),
  akce `default` (klik) a `button` („Falešný poplach“) jen u serveru se schopností `actions`; tělo s escapovanými `& < >`,
  když server hlásí `body-markup`; stejný identifikátor (aktualizace, test) nahradí notifikaci přes `replaces_id`.
  Plasma 6.8.3 hlásí: body, body-hyperlinks, body-markup, body-images, icon-static, actions, persistence, inline-reply,
  sound, x-kde-url.
- **Kliky:** signály `ActionInvoked` a `NotificationClosed` jen od vlastníka `org.freedesktop.Notifications` (Tmds
  převádí dobře známé jméno na unikátní; jiný proces na sběrnici klik nepodvrhne), id → argument podle mapy zobrazených
  notifikací, cizí id se ignoruje; argument jde do `ToastActivationRouter.ActivateAsync` (thread-safe, jako kliky
  z Windows). Plasma po kliknutí pošle `ActivationToken`, `ActionInvoked(id, "default")` a `NotificationClosed(id, 3)`
  (ověřeno `dbus-monitor`). **Klik po ukončení aplikace** nic neotevře: server signál pošle, ale nikdo ho nepřijme
  (specifikace nezná spuštění aplikace kvůli kliknutí; Plasma notifikaci zavře).
- **Bez serveru:** `RequestAuthorizationAsync` = jméno vlastněné nebo spustitelné sběrnicí; jinak (i bez sběrnice) jedna
  řádka `No notification server (org.freedesktop.Notifications) in this session; notifications are not shown.` a aplikace
  běží dál.
- **Nastavení:** `LinuxNotificationSettings` – stav vždy „povoleno“ (varování a tlačítko „Otevřít nastavení systému“
  skryté, rozhodnutí 2026-11-28), `Open` nic, testovací notifikace jde na server (bez serveru „neúspěch“).
- **Testovací režim:** bez notifikací; `LAYERPEEK_TEST_TOASTS=1` (T-067) zapne skutečné. Úklid testovacích notifikací pro
  macOS se na Linuxu přeskočí (dřív by skončil výjimkou „Only the notifications of the test bundle …“ při ukončení).
  Pozor: testovací režim otevírá adresy jen do `opened-urls.txt`; skutečný prohlížeč s `LAYERPEEK_TEST_REAL_URL_LAUNCHER=1`.
- **Ověřeno na M5 KDE (CachyOS, Plasma 6.8.3, Wayland, simulátor):** notifikace zahájení a dokončení tisku se zobrazily
  (anglicky, jazyk aplikace), klik uživatelem → router otevřel web tiskárny (v testovacím režimu adresy v `opened-urls.txt`,
  s `LAYERPEEK_TEST_REAL_URL_LAUNCHER=1` web simulátoru ve skutečném prohlížeči – potvrzeno uživatelem),
  `Notify` ověřené v `dbus-monitor` (akce, hinty). Ostatní typy, prostředí, poplach s obrázkem a tlačítkem a sezení bez
  serveru → T-270.
- **Testy:** `LinuxNotificationCenterTests` (volání `Notify` se schopnostmi a bez, tlačítko, obrázek, markup, kliky
  a tlačítko, cizí notifikace, zavření, nastavení bez varování a test, jedna řádka bez serveru, úklid přeskočen),
  `SettingsWindowLayoutTests.LinuxNeverWarnsThatNotificationsAreTurnedOff` (UI), `AppServicesTests` (Linux →
  `UserNotificationService` nad `LinuxNotificationCenter`). AOT publish `linux-x64` bez varování.
- **Build a testy:** hostitel CachyOS i kontejner Ubuntu 24.04 – `dotnet build` 0 chyb / 0 varování, `dotnet test`
  11 768 celkem, 10 719 prošlo,
  0 selhalo, 1 049 přeskočeno.
