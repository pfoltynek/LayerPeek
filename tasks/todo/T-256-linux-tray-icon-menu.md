---
id: T-256
title: Linux – ikona a menu v oznamovací oblasti (StatusNotifierItem / AppIndicator)
status: todo
owner: ui-dev
priority: P2
platform: linux
depends_on: [T-253]
---

## Cíl
Tray-only aplikace musí mít na Linuxu funkční ikonu se stavem tiskáren a celé menu (T-007, T-008, T-042, T-116 jako vzor
pro Windows/macOS). Avalonia 12 (`TrayIcon`, `NativeMenu`) na Linuxu exportuje ikonu přes D-Bus StatusNotifierItem a menu
přes DBusMenu (`Avalonia.FreeDesktop`, závislost `Tmds.DBus.Protocol` 0.94.1 už je v grafu závislostí přes
`Avalonia.Desktop`). Dokumentace Avalonie uvádí, že tray funguje „na některých distribucích (ověřeno Ubuntu)“ a GNOME
potřebuje rozšíření AppIndicator (https://docs.avaloniaui.net/docs/reference/controls/tray-icon). Chování na jednotlivých
prostředích je nutné ověřit.

## Rozsah
- Ověřit a zapsat do poznámek na prostředích podle otázky 1 (X11 i Wayland): zobrazení ikony, překreslení při změně stavu
  a průběhu (`ITrayIconSet`), levý / prostřední / pravý klik (SNI `Activate` vs. menu), podmenu tiskáren, zaškrtávací a
  zakázané položky, obrázky tiskáren v menu (T-116 obdoba; DBusMenu `icon-data`), akcelerátory (`MenuAccessKeys`),
  tooltip, ikona po restartu panelu (Plasma / gnome-shell) a při startu dřív, než panel zaregistruje hostitele SNI
  (autostart).
- `TrayHost`: velikost ikon v menu na Linuxu (`PrinterMenuIconSize`, dnes jen `Windows(...)` a `MacOS(...)` na
  `TrayHost.cs:321`) – metrika podle škálování obrazovky.
- Sada ikon: barevná (jako Windows) vs. monochromatická/symbolická (jako macOS „template“) – otázka 3.
- Chování, když hostitel SNI chybí (GNOME bez rozšíření, minimální WM): aplikace bez ikony není ovladatelná – otázka 2.
- Chyby Avalonie nalezené při ověření: zapsat, nahlásit upstream (bez vlastní opravy v Avalonii) a otevřít navazující úkol.

## Akceptační kritéria
- [ ] Ikona se stavem a průběhem a celé menu fungují na všech prostředích z otázky 1, výsledky (prostředí × X11/Wayland)
      v tabulce v poznámkách
- [ ] Ikony tiskáren v menu mají na Linuxu správnou velikost (nebo je jejich absence zdokumentovaná, pokud DBusMenu
      obrázky v podání Avalonie nepodporuje)
- [ ] Chybějící hostitel SNI se řeší podle rozhodnutí (otázka 2)
- [ ] Testy (unit / headless) pro linuxovou větev výběru velikosti a sady ikon
- [ ] `docs/architecture.md` – řádek „Ikona“ v tabulce platforem doplněn o Linux
- [ ] `dotnet build` a `dotnet test` bez chyb a varování

## Otevřené otázky
1. **Podporovaná desktopová prostředí** (blokuje úkol). Možnosti: (a) KDE Plasma 6 + GNOME (s rozšířením AppIndicator,
   výchozí na Ubuntu); (b) navíc Xfce, Cinnamon, …; (c) jen KDE Plasma. **Doporučení:** (a) jako oficiálně ověřené, ostatní
   prostředí se SNI „mělo by fungovat“.
2. **Bez hostitele SNI** – (a) při startu zobrazit okno/notifikaci „oznamovací oblast není dostupná“ s odkazem do příručky
   a skončit; (b) běžet dál bez ikony (sledování a notifikace fungují, ovládání ne); (c) otevřít náhradní malé okno se
   stejnými příkazy. Jde o UX rozhodnutí. **Doporučení:** (a).
3. **Styl ikony v panelu** – (a) barevná ikona jako na Windows; (b) monochromatická symbolická ikona přizpůsobená tématu
   panelu jako na macOS (vyžaduje ui-designer, světlé/tmavé téma). **Doporučení:** (a) pro MVP (stavové barvy nesou
   informaci), (b) případně později.
4. **X11 vs. Wayland** – Avalonia 12.1 má nativní backend Wayland (balíček `Avalonia.Wayland`, z preview přešel v 12.1,
   https://avaloniaui.net/blog/release-12-1); bez něj běží aplikace na Waylandu přes XWayland. Možnosti: (a) zůstat na
   X11/XWayland (méně omezení pro pozici oken, T-260); (b) přejít na `Avalonia.Wayland` (nutné ověřit licenci, AOT/trim
   kompatibilitu a pozicování oken). **Doporučení:** (a) pro MVP, (b) samostatný průzkum později.

## Poznámky k implementaci
(vyplní agent po dokončení)
