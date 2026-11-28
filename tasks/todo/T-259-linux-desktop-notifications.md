---
id: T-259
title: Linux – notifikace (Desktop Notifications přes D-Bus)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-256, T-258]
---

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
  hint – souvisí s `.desktop` souborem z T-265).
- Kliknutí na notifikaci, když aplikace mezitím skončila – Linux notifikaci po skončení procesu neaktivuje; zapsat chování.
- `ISystemNotificationSettings` na Linuxu: ve specifikaci neexistuje dotaz „notifikace vypnuté“ – rozhodnout, zda Nastavení
  na Linuxu skryje varování a tlačítko „Otevřít nastavení systému“ (otázka 2). Testovací notifikace z Nastavení (T-101)
  funguje.
- Testovací režim (T-044 / T-067): žádné skutečné notifikace kromě explicitního přepínače.
- Testy s falešným D-Bus serverem nebo abstrakcí nad voláním (bez skutečného sezení D-Bus v CI).
- Licence a AOT případné nové závislosti ověřit a zapsat (stejná knihovna D-Bus jako T-258, otázka 1 tam).

## Akceptační kritéria
- [ ] Notifikace všech typů se na prostředích z T-256 (otázka 1) zobrazí s textem v jazyce aplikace
- [ ] Klik na notifikaci otevře web tiskárny; tlačítko „Falešný poplach“ funguje tam, kde server akce podporuje, jinde se
      notifikace zobrazí bez tlačítka
- [ ] Obrázek poplachu se zobrazí, kde to server podporuje; dočasné soubory se uklízejí (`AlarmNotificationImages`)
- [ ] Bez serveru notifikací (`org.freedesktop.Notifications` nedostupné) aplikace běží dál, zapíše jeden řádek do logu
- [ ] Testy pro linuxovou implementaci, bez reflexe (AOT)
- [ ] `docs/architecture.md` – řádek „Notifikace“ doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Rozhraní** (blokuje úkol). Možnosti: (a) `org.freedesktop.Notifications` přímo (funguje všude mimo sandbox); (b)
   portál `org.freedesktop.portal.Notification` (nutný v sandboxu Flatpak/Snap, ale v GNOME bez obrázku z cesty a s jiným
   modelem aktivace); (c) obojí podle prostředí. Závisí na volbě balení (T-265). **Doporučení:** (a), (b) jen pokud se
   v T-265 zvolí Flatpak.
2. **Varování „notifikace jsou vypnuté“ v Nastavení na Linuxu** – (a) skrýt (nelze zjistit); (b) zobrazit stálou
   informaci „zkontrolujte nastavení notifikací prostředí“. Nové texty by šly do všech `Strings.*.resx`. **Doporučení:** (a).

## Poznámky k implementaci
(vyplní agent po dokončení)
