# Transmission Remote GUI

Natív **SwiftUI macOS** távoli vezérlő ("remote GUI") a [Transmission](https://transmissionbt.com/)
BitTorrent-daemonhoz, az RPC protokollon keresztül. A klasszikus
[transgui](https://github.com/transmission-remote-gui/transgui) (Lazarus/Free Pascal) modern,
tiszta lapról írt macOS-újragondolása.

> **Clean-room reimplementáció:** csak a funkciókat veszi alapul, más projekt kódját nem.
> A teljes forrás önállóan, Swiftben íródott.

*Nyelvek: [English](README.md) | Magyar | [简体中文](README.zh-CN.md)*

## Funkciók

- Torrent-lista oszlopokkal (név, állapot, haladás, méret, ↓/↑ ráta, ETA, arány, peerek, hozzáadva, **utolsó aktivitás**), gyors natív rendezéssel
- **Testreszabható oszlopok**: jobb klikk a lista fejlécén → oszlopok ki/be — plusz oszlopok: befejezve, hátralévő, letöltve, feltöltve, letöltési mappa, **seedek / leecherek** (csatlakozott, és a trackerek szerinti swarm-méret — pl. `3 (120)`), tracker, címkék (kattintásra a listában pipálhatók / létrehozhatók); a sorrend, a szélesség és a láthatóság megmarad, az *Alapértelmezett oszlopok* visszaállítja
- Sidebar szűrők + darabszámok (Összes / Letöltés alatt / Kész / Aktív / Inaktív / Leállítva / Hibás), plusz **tracker**, **letöltési mappa** és **címke (kategória)** szűrők darabszámmal (a címkék szekcióban **Címke nélkül** sor is van a címke nélküli torrentekhez) — egymással és az állapotszűrővel is kombinálhatók; a szekció **Összes …** sora (vagy a kijelölt sorra újra kattintás) csak azt a szűrőt kapcsolja ki
- Keresés a listában
- Torrent hozzáadása **magnet linkből / URL-ből**, **`.torrent` fájlból**, valamint **drag & drop**pal az ablakra
- **Letöltési mappa választása** a hozzáadás ablakban — szerveroldali útvonal csak az adott torrenthez (alapból a daemon letöltési mappája, ami nem változik), szerverenkénti **kedvenc** és **legutóbb használt** mappákkal
- **Címkék választása hozzáadáskor**: meglévők bepipálása vagy új címke létrehozása (Transmission 3.00+; a 4.x már a hozzáadási kérésben megkapja)
- **Megnyitás / dupla klikk** egy `.torrent`-en a Finderben, **magnet link** a böngészőben vagy **drag & drop** — hozzáadás előtt megkérdezi a célmappát (ha az app nem futott, a csatlakozás után). A párbeszédablak felkínálja a szerver útvonal-hozzárendeléseinek távoli mappáit; a Mégse nem ad hozzá torrentet. A fájlválasztás után is a Hozzáadás gombbal kell megerősíteni.
- Indítás / leállítás / törlés (opcionálisan az adatokkal együtt), **ellenőrzés (verify)** és **újrabejelentés (reannounce)** — a toolbarról vagy a sor **jobbklikk-menüjéből**
- **Letöltési sor átrendezése**: a kijelölt torrentek jobbklikk-menüjében *Sor elejére / Feljebb a sorban / Lejjebb a sorban / Sor végére*. Az opcionális **Sorpozíció** oszlop (alapból rejtett) 1-től számoz és számsorrendben rendez; a táblázat rendezése önmagában nem módosítja a daemon sorát.
- **Jobbklikk (context) menü** a torrent-sorokon, benne ezen felül **áthelyezés** (`torrent-set-location`, „fájlok átmozgatása" kapcsolóval), **átnevezés** (`torrent-rename-path`), valamint név / hash másolása. A kijelölésen belüli kattintás a teljes kijelölésre hat, mint a Finderben.
- **Tulajdonságok csoportos szerkesztése** a kijelölt torrenteken (jobb klikk → *Tulajdonságok…*): letöltési / feltöltési korlát, a globális sebességkorlátok figyelembevétele, sávszélesség-prioritás, peer-limit és címkék. Ahol a torrentek eltérnek, *Vegyes* látszik; semmi sem változik, amit nem módosítasz. A címkék **hozzáadhatók / eltávolíthatók** (a többi címke megmarad) vagy **teljes listaként cserélhetők** (címkékhez Transmission 3.00+ kell)
- **Címkék a jobb klikkes menüből**: *Címkék* almenü az összes ismert címkével — pipa, ha minden kijelölt torrenten rajta van (kötőjel, ha csak némelyiken); kattintásra a teljes kijelölésre felteszi / leveszi, plusz *Összes címke eltávolítása* és *Új címke…*
- **Részletek panel** (⌘I) tabokkal: **Általános / Fájlok / Peerek / Trackerek**; peerek **országzászlóval** (beépített, offline országadat — lásd [Peerek](#peerek)), a Peerek és Trackerek fül minden oszlopa **rendezhető**, a címek számsorrendben; **fájlok mappafában**: kibontható/összecsukható mappák összesített mérettel és haladással, a mappa jelölőnégyzete (részleges kijelölésnél vegyes) és prioritása egyetlen hívással a benne lévő összes fájlra hat, egy fájl vagy mappa **megjeleníthető a Finderben**, ha van rá útvonal-hozzárendelés; **torrentenkénti sebességkorlát**; **címkék/kategóriák** szerkesztése: pipás menü a meglévő címkékkel, plusz hozzáadás / törlés — a meglévő címkék sorrendje megmarad, vesszős címkét nem enged (a Transmission elutasítja)
- **Részletek panel** (⌘I) tabokkal: **Általános / Fájlok / Peerek / Trackerek**; amíg nincs kijelölt torrent, a panel félreáll, és a lista kapja a teljes szélességet, a következő kijelölésnél ugyanazzal a füllel és az általad behúzott szélességgel tér vissza (kijelölés nélkül a ⌘I így is megnyitja); peerek **országzászlóval** (beépített, offline országadat — lásd [Peerek](#peerek)), a Peerek és Trackerek fül minden oszlopa **rendezhető**, a címek számsorrendben; **fájlok mappafában**: kibontható/összecsukható mappák összesített mérettel és haladással, a mappa jelölőnégyzete (részleges kijelölésnél vegyes) és prioritása egyetlen hívással a benne lévő összes fájlra hat, egy fájl vagy mappa **megjeleníthető a Finderben**, ha van rá útvonal-hozzárendelés; **torrentenkénti sebességkorlát**; **címkék/kategóriák** szerkesztése
- Tracker hozzáadása és eltávolítása egy torrentnél a Trackerek táblázat alatti + / − gombokkal; az eltávolítás megerősítést kér. A meglévő URL-ek és trackercsoportok megmaradnak, Transmission 3.00 és 4.x támogatással.
- **Torrent-szabályok** — trackerenkénti, címkénkénti vagy név szerinti szabályok seed arányra, idle-limitre, sebességkorlátra és címkékre, vagy leállításra. Az első illeszkedő nyer, minden torrent egyszer sorolódik be (a kézi beállítást sosem írja felül), és minden változás előbb **szárazfutásban** látszik. Az arány/idle limitet a daemon tartja be, így zárt app mellett is él. [Képek ↓](#torrent-szabályok)
- **RSS auto-letöltő** — figyelt feed-ek + cím-szűrő szabályok (tartalmazás vagy `/regex/`) → automatikus torrent-hozzáadás, duplikátum-szűréssel
- **Figyelt mappa** — A Beállítások → Szerverek → Szerkesztés → Figyelt mappa lapon szerverenként egy helyi mappa választható. Az app futás közben elküldi a még feldolgozatlan `.torrent` fájlokat az adott szerverre, amely az alapértelmezett letöltési mappát használja. A szerver visszaigazolása után a fájl `.torrent.added` végződést kap. A démon által sérültként elutasított fájlok `.torrent.invalid` végződést kapnak. A 10 MB-nál nagyobb fájlokat az app kihagyja, a fájlrendszerhibák pedig a Figyelt mappa lapon jelennek meg.
- **HTTP vagy HTTPS** szerverenként — sima HTTP-vel bármilyen hosztnév elérhető, nem csak a helyi hálózat; a szerver-szerkesztő figyelmeztet, ha a jelszó titkosítatlanul menne át az interneten
- **mTLS kliens-tanúsítvány** hitelesítés (opcionális `.p12` szerverenként) olyan reverse proxyhoz, ami megköveteli
- **JSON-RPC 2.0** a Transmission 4.1+ verzióival — automatikusan felismerve, régebbi daemonnal a klasszikus protokoll; a Beállítások → Szerverek → Szerkesztés → RPC protokoll alatt bármelyik rögzíthető
- **Sebesség-grafikon** — élő mini-chart a sidebarban, részletes **Statisztika panel**, és Stats-szerű **menüsor-popover**. A szűrőlista az állapotsáv felett görgethető, ezért a hosszú trackerlista nem takarja el a kapcsolat adatait és a grafikont.
- **Sorrendi („streaming") letöltés** (Transmission 4.1+) — a darabok sorrendben töltődnek, így a média nézhető letöltés közben; hivatalos GUI/Web UI még nem tudja
- **Több szerver**, kezelés a Beállításokban; a jelszó a **Keychain**ben; **induláskori auto-connect** a legutóbbi szerverhez
- **Megjelenítés a Finderben** szerverenkénti távoli–helyi [útvonal-hozzárendelésekkel](docs/path-mappings.md), csatolt megosztásokhoz (a menüpont akkor jelenik meg, ha a szerverhez van hozzárendelés)
- **Ablak és menük**: a Részletek panel **jobbra vagy alulra** tehető (a Részletek gomb melletti nyíllal vagy *Nézet → Részletek helye*); az oldalsáv szakaszai összecsukhatók, és úgy is maradnak; *Szerver → Csatlakozás / Kapcsolat bontása* (⌘K / ⇧⌘K) kilépés nélkül leállítja a lekérdezést; *Ablak → Fő ablak* (⌘1) újranyitja a bezárt ablakot; az áthelyezés ablakban is ott vannak a kedvenc és legutóbbi mappák, útvonal-hozzárendeléssel pedig mindkét ablakban **kiválasztható a mappa a csatolt megosztáson**, és szerveroldali útvonallá alakul; több torrentnél a Megjelenítés a Finderben minden érintett mappát megnyit
- **Fájlok fül** tömör oszlopokkal (név, méret, kész, prioritás); több fájl vagy mappa kijelölhető, és jobbklikkel egyszerre letölthetők / kihagyhatók, vagy állítható a prioritásuk. A **menüsor-elem** egyetlen kattintási felület (ikon és sebesség), és elrejthető a Beállítások → Általános alatt (ilyenkor a Dock-ikon marad). **Port teszt** a peer port mellett (Beállítások → Peerek). A Beállítások fülei a kapcsolat bontását és újrafelvételét azonnal követik
- Teljes **session-beállítások** (sebesség, peerek, hálózat, sorok, letöltés, seedelés) — azonnali `session-set` írással
- **Turtle mód** egy kattintással, plusz **sávszélesség-ütemező** (turbó automatikus be/ki napszak és hét napja szerint)
- **Értesítés** a torrent letöltésének befejeződésekor
- **Menüsor (tray) ikon** le/fel sebességgel és élő grafikonnal; a **Dock-ikon elrejthető** (csak a menüsorban él)
- UI-nagyítás (⌘+ / ⌘− / ⌘0), függőlegesen középre igazított torrentlista-szöveg minden nagyításnál, automatikus, állítható időközű frissítés
- **Többnyelvű felület**: angol, magyar, egyszerűsített kínai és francia, futásidőben váltható (Beállítások → Általános); különálló, újrahasznosítható [nyelvi csomagok](docs/localization.md)
- **Világos, sötét vagy rendszer szerinti megjelenés** (Beállítások → Általános): azonnal érvényes minden ablakra, lapra és párbeszédablakra; a „Rendszer” a macOS-t követi, az automatikus világos/sötét váltással együtt
- **Frissítés-ellenőrzés**: naponta egyszer (és az app menüjéből: *Frissítések keresése…*) — az új kiadás csak egy kis link az oldalsávban (nincs felugró ablak), Homebrew-os telepítésnél a `brew upgrade` paranccsal; a *Kihagyom ezt a verziót* megmarad
- **Bekapcsolható, névtelen használati statisztika** — csak ha bekapcsolod a Beállítások → Általános fülön; lásd [Adatvédelem](https://github.com/epaxpax/transmission-remote-gui/blob/main/README.hu.md#adatvédelem)

Ha a Maces app bezárása után is figyelni szeretnél egy mappát a szerveren, állítsd be a Transmission démon `watch-dir` és `watch-dir-enabled` beállításait. Ezek RPC-n keresztül nem érhetők el.

## Torrent-szabályok

<p>
  <img src="docs/rules.png" width="49%" alt="Szabályok ablak">
  <img src="docs/rule-editor.png" width="49%" alt="Szabály-szerkesztő">
</p>
<p><img src="docs/rules-dry-run.png" width="60%" alt="Szárazfutás: mit változtatna"></p>

## Peerek

<p><img src="docs/peers.png" width="408" alt="Peerek fül: minden peerhez országzászló, számsorrendű címek, rendezhető kliens / kész / sebesség oszlopok"></p>

A peer országát **az app maga keresi ki**, egy táblából, ami az [IP Geolocation by DB-IP](https://db-ip.com) adatából készül (*IP to Country Lite*, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)), és minden kiadással frissül. Peer-cím sehova nem megy ki. Privát és ismeretlen címnek nincs zászlója; a zászló fölé húzva látszik az ország neve.

## Adatvédelem

Az app a Transmission-daemonnal (daemonokkal) beszél, és csak beleegyezéssel vagy beállítás szerint két szolgáltatással:

- **Peer-országzászlók**: nem kell hozzájuk szolgáltatás, a keresés az apppal szállított táblában fut.
- **Frissítés-ellenőrzés** (alapból be, Beállítások → Általános): naponta egyszer lekérdezi az `api.github.com`-tól a legfrissebb kiadás számát. Rólad vagy a torrentjeidről semmi nem megy ki, és semmi nem ugrik fel: az új kiadás csak egy kis link az oldalsávban.
- **Névtelen használati statisztika** (alapból ki, és felugró ablakban sem kéri; a Beállítások → Általános fülön kapcsolható be): naponta legfeljebb egy kérés a [GoatCounter](https://www.goatcounter.com/) felé, benne csak az **app verziója, a macOS főverzió és a daemon főverzió.alverziója**, pl. `/app/0.1.9/macos-15/tr-4.1`. Nincs azonosító, süti, nyelvi beállítás, szervercím vagy torrent-adat. Mint minden webes kérés, az IP-címedről érkezik; a GoatCounter legfeljebb az országot számolja ki belőle, az IP-t nem tárolja. Bármikor újra kikapcsolható.

## Felépítés

| Réteg | Tartalom |
|-------|----------|
| `TransmissionKit` | UI-független mag: `RPCClient` (409 handshake, basic auth, klasszikus és JSON-RPC 2.0 protokoll), Codable modellek, tipizált RPC-wrapperek, formázók. Tesztelhető daemon nélkül. |
| `TransmissionLocalization` | UI-független nyelvi csomagok, nyelvválasztás, tartalék fordítás és nyelvi beállítás. |
| `TransmissionRemoteGUI` | SwiftUI app: `AppModel` (`@Observable`), `NavigationSplitView` + inspector, tray, beállítások. |
| `KitTests` | Önálló teszt-futtató (a CLT toolchainben nincs XCTest). |
| `LocalizationTests` | Fordítási lefedettség, nyelvválasztás, mentés és állapotformázás tesztjei. |

A kliens mindkét Transmission RPC protokollt beszéli. A **klasszikussal** indul
(`{"method":"torrent-get","arguments":{…},"tag":N}`, camelCase/kebab-case mezők), amelyet minden
3.x-től kezdődő daemon ért, és **JSON-RPC 2.0**-ra vált
(`{"jsonrpc":"2.0","method":"torrent_get","params":{…},"id":N}`, snake_case mezők), amint a
daemon 6.0.0 vagy újabb RPC-verziót jelez (Transmission 4.1+) a 409-es handshake
`X-Transmission-Rpc-Version` fejlécében vagy a `session-get` válaszában. A protokoll
szerverenként rögzíthető is.

## Követelmények

- macOS 14+, Apple Silicon vagy Intel (a kiadás universal binary)
- Swift 6 toolchain (teljes Xcode **nem** szükséges, a Command Line Tools elég)

## Build / futtatás / teszt

```sh
swift build                            # fordítás
swift run TransmissionRemoteGUI        # app indítása (fejlesztéshez)
swift run KitTests                     # egységtesztek (RPC envelope, 409 handshake, modell-dekódolás, URL-normalizálás, szabálymotor)
swift run LocalizationTests            # nyelvi csomagok, kínai/francia fordítások, mentés és állapotok
```

### Telepíthető `.app` bundle

Teljes Xcode nélkül is előállítható egy dupla-kattintható alkalmazás:

```sh
./Scripts/build-app.sh          # → "dist/Transmission Remote GUI.app" (release build, ikon, ad-hoc aláírás)
./Scripts/build-app.sh --dmg    # + hordozható .dmg
```

A build havonta egyszer letölti a DB-IP havi országfájlját (a `.build/geoip/`-ben tárolja), és a `Scripts/geoip.py` zászlótáblát készít belőle; offline egy kész tábla adható meg: `GEOIP_TABLE=<fájl> ./Scripts/build-app.sh`.

Ezután húzd a **Transmission Remote GUI.app**-ot az `/Applications` mappába. Az ad-hoc aláírás miatt
a bundle a saját gépeden fut; más gépre való terjesztéshez Apple Developer ID + notarizáció kell.

### Homebrew

```sh
brew install --cask epaxpax/tap/transmission-remote-gui-macos
```

Az `/Applications`-be telepít. Ad-hoc aláírt (nem notarizált) — a cask leveszi a letöltési
karantént, így Gatekeeper-figyelmeztetés nélkül indul. A `-macos` utótag elkerüli a névütközést
a Homebrew core (elavult) `transmission-remote-gui` cask-jával.

### UI-tesztek (Xcode nélkül)

A `Scripts/uitest/` a lefordított app egy **izolált másolatát** vezérli (külön bundle ID és home —
a saját szervereidhez és beállításaidhoz nem nyúl) egy eldobható, dockeres Transmission daemon
ellen, Accessibility-n, valódi egéreseményeken és képernyőképeken át:

```sh
./Scripts/build-app.sh
./Scripts/uitest/helper/build-helper.sh        # egyszer; utána engedélyezd a „TRGUI UITest Helper”-t:
                                               # Rendszerbeállítások → Adatvédelem → Kisegítő lehetőségek
python3 Scripts/uitest/test_open_with.py       # Megnyitás / magnet linkek
python3 Scripts/uitest/test_context_menu.py    # sor-menü minden oszlopon
python3 Scripts/uitest/test_properties.py      # csoportos tulajdonság-szerkesztő: vegyes értékek, csak a módosított mező megy ki
python3 Scripts/uitest/test_columns.py         # fejléc-menü: oszlopok ki/be, megmaradás, visszaállítás
python3 Scripts/uitest/test_queue.py           # sormozgatás, többes kijelölés, szűrt/rendezett lista (tr3 + tr4)
python3 Scripts/uitest/test_trackers.py        # tracker add/remove, tiers and sidebar cache (tr3 + tr4)
python3 Scripts/uitest/test_detail_tabs.py     # detail tab selection while switching torrents and loading metadata
python3 Scripts/uitest/test_filters.py         # sidebar tracker- / mappaszűrők, „Összes” sorok
python3 Scripts/uitest/test_peers.py           # Peerek fül: zászlók, rendezés (kitalált peerek helyi proxyn át)
python3 Scripts/uitest/test_path_mappings.py   # Megjelenítés a Finderben útvonal-hozzárendeléssel (helyi mock szerver)
python3 Scripts/uitest/test_file_tree.py       # Fájlok fül fája: kibontás, mappa-kijelölés/prioritás (helyi mock szerver)
python3 Scripts/uitest/test_updates.py         # frissítés-ellenőrzés + opt-in statisztika (helyi szerverrel)
python3 Scripts/uitest/test_add_download_dir.py # hozzáadás ablak: torrentenkénti letöltési mappa, kedvencek, előzmények
python3 Scripts/uitest/test_labels.py          # címkeválasztók: hozzáadás ablak, lista oszlop, részletek panel
python3 Scripts/uitest/test_appearance.py     # világos / sötét / rendszer a főablakon, megmaradás
python3 Scripts/uitest/test_rules.py "dist/Transmission Remote GUI.app"
UITEST_DAEMON=tr4 python3 Scripts/uitest/test_rules.py …   # 3.00 helyett Transmission 4.x ellen
```

Ugyanezek a suite-ok minden pull requestnél a GitHub Actionsön is lefutnak (`UI tests` workflow),
Apple silicon macOS runneren, natív Transmission 3.00 és 4.x daemon ellen — ott nem kell Docker
és kézi Accessibility-engedély (a runnert a `Scripts/uitest/ci-*.sh` készíti elő).

### Tesztelés valódi daemonnal

```sh
brew install transmission-cli
transmission-daemon --foreground --port 9091
# majd az appban: Beállítások (⌘,) → Szerverek → +  →  127.0.0.1 : 9091
```

## Közreműködők

Köszönet mindenkinek, aki kóddal segített:

- [@chenz93](https://github.com/chenz93) — szerverenkénti figyelt mappa
- [@metalnodeug](https://github.com/metalnodeug) — francia fordítás, HTTP-s szerverek, címkeválasztók, világos/sötét megjelenés, kompakt részletek panel

## Licenc

[MIT](LICENSE) © 2026 Viktor Falcsik

Az appba épített peer-országtábla az [IP Geolocation by DB-IP](https://db-ip.com) adatából készül, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) licenc alatt.
