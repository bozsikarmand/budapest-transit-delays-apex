#!/usr/bin/env python3
"""forditas_general.py - nativ text-message forditas generalasa az appforrasbol.

Atalakitja az app .apx fajljait: a kivalasztott felhasznalobarat szovegeket
(title/label/heading/footerText/htmlCode, a ```sql tombok KIVETELEVEL)
&{KFG_...}. hivatkozasokra csereli, es legeneralja a
apex/shared-components/messages.apx-t (hu + en bejegyzesekkel).

A HU->EN szotar forrasa a kfg-theme.js T-mapja + a HIANYZO dict itt lent.
Futtatas: python3 scripts/forditas_general.py        (atomi: elobb mentes!)
"""
import glob, json, os, re, shutil, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
A = os.path.join(ROOT, 'apex')

# konyvtar: HU szoveg -> EN (a theme T-mapjabol toltodik, ez a kiegeszites)
HIANYZO = {
    'Késésfigyelő': 'Delay Monitor',
    'Események (db)': 'Events (count)',
    'A CV minél magasabb, annál jobban összetorlódnak a járművek (a „plusz várakozás" az utasra eső többletperc). A sűrű vonalakon (pl. 4-6) ez a szám sokkal fontosabb, mint a menetrendi késés.':
        'The higher the CV, the more vehicles bunch up (“extra waiting” is the additional minutes per passenger). On high-frequency routes (e.g. 4-6) this number matters much more than timetable delay.',
    '&APP_TITLE. - Log In': '&APP_TITLE. - Log In', '&APP_TITLE.': '&APP_TITLE.',

    'Username': 'Username', 'Sign In': 'Sign In', 'Remember username': 'Remember username',
    'Password': 'Password', 'Kijelentkezés': 'Sign Out', 'EN': 'EN', '&APP_USER.': '&APP_USER.',

    'A rendszer minden reggel automatikusan elkészíti és kiküldi (push-ban is) az előző nap elemzését – a tegnapi napon kívül nincs még történet, ahogy gyűlik az adat, a napi sorok visszakereshetők lesznek.':
        'Every morning the system automatically prepares and sends (via push too) the analysis of the previous day – apart from yesterday there is no history yet; as data accumulates, the daily rows become searchable.',
    'A rendszer óránként összeveti minden vonal pontosságát a saját napi átlagával – ha egy órában szokatlanul sokat késnek a járatok (+20 pontnál nagyobb eltérés), itt jelenik meg a jelzés. Üres lista = minden vonal a megszokottan megy. Push-értesítés a fejléc harang ikonjával kapcsolható.':
        'Every hour the system compares each route’s punctuality with its own daily average – if trips are unusually late in an hour (deviation over +20 points), the alert appears here. An empty list means every route is running as usual. Push notifications can be enabled with the bell icon in the header.',
    'Késésfigyelő AI asszisztens': 'Delay Monitor AI assistant',
    'Mai hálózati pontszám (átlag a választott vonalakon)': "Today's network score (average of selected routes)",
    'Ez a mérő a mai nap átlagos megbízhatósági pontszáma a választott vonalakon – 100 = minden járat pontosan ment, minél lejjebb áll a mutató, annál többet kellett az utasoknak várakozniuk.':
        'This gauge shows the average reliability score of the selected routes today – 100 = every trip ran on time; the lower the needle, the more passengers had to wait.',
    'Nap': 'Day',
    'Ez a görbe a hálózat átlagos napi pontszámát mutatja napok szerint – így látható, hogy a közlekedés általános pontossága javul-e vagy romlik az idő előrehaladtával.':
        'This curve shows the network’s average daily score by day – so you can see whether overall punctuality improves or deteriorates over time.',
    'A táblázat ugyanazokat a vonalakat sorolja ki számszerűen – minden szám mögött ennyi megfigyelés áll, így látható, mennyire megbízható az adat.':
        'The table lists the same routes numerically – every number is backed by this many observations, so you can see how reliable the data is.',
    'Megfigyelések': 'Observations',
    'A lista azokat a megállókat sorolja, ahol a járatok átlagosan a legtöbbet késtek ma – a késés halmozódása jelzi, hol keletkezik a probléma a vonal mentén.':
        'The list shows the stops where trips were on average the most delayed today – the accumulation of delay shows where the problem originates along the route.',
    'Átlagos követés (perc)': 'Average headway (min)',
    'A táblázat a kiválasztott vonalon mért járműkövetést mutatja – a CV minél magasabb, annál jobban összetorlódnak a járművek, és a „plusz várakozás" az utast ezen felül érő többletmásodperc (sűrű vonalakon ez a fontosabb szám, mint a menetrendi késés).':
        'The table shows the measured headway on the selected route – the higher the CV, the more vehicles bunch up; “extra waiting” is the additional seconds per passenger (on high-frequency routes this matters more than timetable delay).',
    'Eltelt idő megszakítás nélkül': 'Elapsed time without interruption',
    'A mérő a TRIP_UPDATES és VEHICLE_POSITIONS feedek sikeres lekérdezései alapján számol – megszakításnak az minősül, ha 5 percnél hosszabb szünet áll be a percenkénti gyűjtésben; az eltelt idő ezredmásodperc-pontosan minden másodpercben frissül.':
        'The meter is based on successful requests of the TRIP_UPDATES and VEHICLE_POSITIONS feeds – an interruption is a gap longer than 5 minutes in the per-minute collection; the elapsed time updates every second with millisecond precision.',

    'A rendszer percenként gyűjti a budapesti közösségi közlekedés valós idejű adatait (BKK GTFS-RT), és azt mutatja meg, hogy <b>melyik vonalon, mikor romlik el a menetrend</b> – és mennyi plusz várakozást jelent ez az utasnak. Adatforrás: BKK Zrt., CC BY 4.0.':
        'The system collects real-time data of Budapest public transport every minute (BKK GTFS-RT) and shows <b>on which route the timetable breaks down, and when</b> – and how much extra waiting this means for passengers. Data source: BKK Zrt., CC BY 4.0.',
    'AI asszisztens - kérdezz a késésekről!': 'AI assistant – ask about the delays!',
    'AI asszisztens': 'AI assistant',
    'A térkép két dolgot mutat egyszerre: a <b>járművek élő helyzetét</b> az elmúlt 3 percben (pontok) és azt, hogy <b>melyik megállóban mennyit késnek</b> ma a járatok (a pirosabb nagyobb késést jelent). Így látható, hogy hol keletkezik a késés.':
        'The map shows two things at once: <b>live vehicle positions</b> from the last 3 minutes (dots) and <b>how much trips delay at each stop</b> today (redder means bigger delay). This shows where the delay is born.',
    'Ez az oldal azt mutatja, hogy a gyűjtő <b>tényleg folyamatosan fut</b>: a megszakítás nélküli rögzítés ideje ezredmásodperc-pontossággal, óránként hány lekérdezés sikerült, mennyi jármű és járat látszott az adatban, és hol vannak lyukak.':
        'This page proves the collector <b>really runs continuously</b>: the interruption-free recording time to millisecond precision, how many requests succeeded per hour, how many vehicles and trips were seen, and where the gaps are.',
    'A megbízhatóságot nem egyszerűen „hány perc a késés"-sel mérjük, hanem <b>medián + 90. percentilis indulási késéssel</b> és az <b>5 percnél nagyobb késések arányával</b> – így egy-egy elakadt jármű nem torzítja el az egész vonal képét. Sűrű vonalon (4-6) a menetrendi késés helyett a <b>járművek követési szabálytalansága</b> számít, mert az utas úgyis felszáll az elsőre – a plusz várakozás a követés szórásából adódik. A teljes definíció a MODSZERTAN.md-ben olvasható.':
        'Reliability is not simply “how many minutes late”: we measure it with <b>median + 90th percentile departure delay</b> and the <b>share of delays over 5 minutes</b> – so one stuck vehicle does not distort the picture of the whole route. On high-frequency routes (4-6) the <b>headway irregularity</b> matters instead of timetable delay, because passengers just board the first vehicle – the extra waiting comes from the variance in headways. The full definition is in MODSZERTAN.md.',
    'Ez az oldal összegzi, <b>mit tud a rendszer</b>: az alapfunkciókat és az extrákat a készültségi fokukkal. A lista a repó README-jével és a FEJLESZTÉSI-IRÁNYOK.md fájllal együtt értendő – ami „tervben" áll, ott az ntfy-s vagy más megoldás már most is működik.':
        'This page summarizes <b>what the system can do</b>: the core features and the extras with their completion status. Read it together with the repo README and FEJLESZTESI-IRANYOK.md – items marked “planned" already have a working substitute (e.g. ntfy).',
}

PROPS = re.compile(r'^(\s*)(title|label|heading|footerText):\s*(.+?)\s*$')
SKIP_FILES = set()

def theme_dict():
    s = open(os.path.join(A, 'shared-components/static-files/js/kfg-theme.js'), encoding='utf-8').read()
    m = re.search(r'var T = \{(.*?)\n  \};', s, re.S)
    d = {}
    if m:
        for mm in re.finditer(r"'((?:[^'\\]|\\.)*)':\s*'((?:[^'\\]|\\.)*)'", m.group(1)):
            d[mm.group(1)] = mm.group(2)
    d.update(HIANYZO)
    return d

T = theme_dict()
import json as _json, os as _os
_sup = _os.path.join(_os.path.dirname(_os.path.abspath(__file__)), 'forditas_supplement.json')
if _os.path.exists(_sup):
    T.update(_json.load(open(_sup, encoding='utf-8')))
print(f'szótár: {len(T)} bejegyzés')

def slug(text, used):
    base = re.sub(r'[^A-Za-z0-9]+', '_', text).strip('_').upper()[:36] or 'MSG'
    # ekezetek nelkul, de maga az azonosito angol szavakat kap a szotarbol ha lehet
    en = T.get(text)
    if en:
        base = re.sub(r'[^A-Za-z0-9]+', '_', en).strip('_').upper()[:36] or base
    name = 'KFG_' + base
    n, i = name, 2
    while n in used:
        n = f'{name}_{i}'; i += 1
    used.add(n)
    return n

def process(path, messages, used):
    s = open(path, encoding='utf-8').read()
    lines = s.split('\n')
    out, in_sql = [], False
    colmap_depth = 0
    for ln in lines:
        if '```sql' in ln:
            in_sql = True
        if in_sql:
            out.append(ln)
            if '```' in ln and 'sql' not in ln:
                in_sql = False
            continue
        if re.match(r'^\s*columnMapping\s*\{', ln):
            colmap_depth = 1
            out.append(ln); continue
        if colmap_depth > 0:
            colmap_depth += ln.count('{') - ln.count('}')
            out.append(ln); continue
        m = PROPS.match(ln)
        if m:
            ind, prop, val = m.groups()
            if val.startswith('&{') or val.startswith('<button'):
                out.append(ln); continue
            v = val.strip('"').strip("'")
            en = T.get(v)
            if en is None:
                en = T.get(v.replace(' - ', ' – '))
            name = slug(v, used)
            messages.append((name, v, en or ''))
            q = '"' if ('&' in name or '{' in name) else ''
            out.append(f'{ind}{prop}: &{{{name}}}.')
            continue
        out.append(ln)
    ns = '\n'.join(out)
    if ns != s:
        open(path, 'w', encoding='utf-8').write(ns)
        return True
    return False

used = set()
messages = []
for f in sorted(glob.glob(os.path.join(A, 'pages/*.apx'))) + \
         [os.path.join(A, 'shared-components/lists/navigation-menu.apx'),
          os.path.join(A, 'shared-components/lists/navigation-bar.apx'),
          os.path.join(A, 'shared-components/breadcrumbs/breadcrumbs.apx')]:
    if f in SKIP_FILES or not os.path.exists(f):
        continue
    if process(f, messages, used):
        print('átlakítva:', os.path.basename(f))

hiany = [m for m in messages if not m[2]]
print(f'\nüzenetek: {len(messages)}, lefordítatlan: {len(hiany)}')
for n, hu, _ in hiany:
    print('  HIANY:', hu[:80])

with open(os.path.join(A, 'shared-components/messages.apx'), 'w', encoding='utf-8') as fh:

    for n, hu, en in messages:
        fh.write(f'\ntextMessage {n} (\n    message {{\n        text: {json.dumps(hu, ensure_ascii=False)}\n        language: hu\n    }}\n)\n')
        fh.write(f'\ntextMessage {n} (\n    message {{\n        text: {json.dumps(en, ensure_ascii=False)}\n        language: en\n    }}\n)\n')
print('messages.apx kiírva')
