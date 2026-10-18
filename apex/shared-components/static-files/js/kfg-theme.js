/* Késésfigyelő - világos/sötét téma váltó.
 * Látogatónként működik (localStorage), szerveroldali állapot nélkül:
 * a téma-stílus CSS-fájlját cseréli le (Iris <-> Vita-Dark).
 * A navbar-gomb felirata alapján találja meg a kattintható elemet. */
(function () {
  var KEY = 'kfg-theme';
  var LABEL_RE = /Sötét téma|Világos téma/;

  function findStylesheet() {
    var links = document.querySelectorAll('link[rel="stylesheet"]');
    for (var i = 0; i < links.length; i++) {
      var href = links[i].getAttribute('href') || '';
      if (/Iris\.min\.css|Vita-Dark\.min\.css/.test(href)) return links[i];
    }
    return null;
  }

  // A térkép alapcsempéinek sötét/világos cseréje (a rétegek megmaradnak,
  // mert a jelenlegi style-objektumot módosítjuk és azt állítjuk vissza)
  var DARK_TILES = ['https://a.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png'];
  var LIGHT_TILES = ['https://tile.openstreetmap.org/{z}/{x}/{y}.png'];
  function mapDark(on) {
    try {
      var el = document.querySelector('.a-Map');
      if (!el || !window.apex || !apex.region) return;
      var regionEl = el.closest('.t-Region');
      if (!regionEl || !regionEl.id) return;
      var reg = apex.region(regionEl.id);
      if (!reg || !reg.getMap) return;
      var map = reg.getMap();
      if (!map || !map.getStyle) return;
      var st = map.getStyle();
      var changed = false;
      Object.keys(st.sources || {}).forEach(function (k) {
        var s = st.sources[k];
        if (s && s.type === 'raster' && s.tiles) {
          s.tiles = on ? DARK_TILES : LIGHT_TILES;
          s.attribution = on
            ? '© OpenStreetMap contributors © CARTO'
            : '© OpenStreetMap contributors';
          changed = true;
        }
      });
      if (changed) map.setStyle(st);
    } catch (e) { /* térképes oldal hiánya/API-eltérés esetén némán tovább */ }
  }

  function findNavButton() {
    var as = document.querySelectorAll('a');
    for (var i = 0; i < as.length; i++) {
      if (LABEL_RE.test(as[i].textContent)) return as[i];
    }
    return null;
  }

  function setLabel(mode) {
    var a = findNavButton();
    if (!a) return;
    var lab = a.querySelector('.t-Button-label') || a;
    lab.textContent = (mode === 'dark') ? 'Világos téma' : 'Sötét téma';
  }

  function apply(mode) {
    if (document.body) document.body.classList.toggle('kfg-dark', mode === 'dark');
    var link = findStylesheet();
    if (link) {
      var href = link.getAttribute('href');
      href = (mode === 'dark')
        ? href.replace(/Iris\.min\.css/, 'Vita-Dark.min.css')
        : href.replace(/Vita-Dark\.min\.css/, 'Iris.min.css');
      if (href !== link.getAttribute('href')) link.setAttribute('href', href);
    }
    // sötét módban a világos térképcsempék halványítása (CSS, nem bántja a térképet)
  var styleEl = document.createElement('style');
  styleEl.textContent = 'body.kfg-dark .a-Map { filter: brightness(0.72) contrast(1.05) saturate(0.85); }';
  document.head.appendChild(styleEl);

  // a térkép csempéi: a térkép aszinkron indul, ezért többször próbáljuk
    var darkOn = (mode === 'dark');
    mapDark(darkOn);
    [2500, 6000, 10000, 15000].forEach(function (ms) {
      setTimeout(function () { mapDark(darkOn); }, ms);
    });
    if (findNavButton()) setLabel(mode);
    else document.addEventListener('DOMContentLoaded', function () { setLabel(mode); });
  }

  window.kfgToggleTheme = function () {
    var next = (localStorage.getItem(KEY) === 'dark') ? 'light' : 'dark';
    try { localStorage.setItem(KEY, next); } catch (e) {}
    apply(next);
  };

  // betöltéskor a mentett választás AZONNALI visszaállítása: ez a fájl a
  // body végén töltődik, a <head>-beli CSS-linkek már léteznek, így a csere
  // az első festés előtt megtörténik (nincs világos felvillanás). A
  // térkép-csempecsere továbbra is késleltetve próbálkozik (lent).
  if (localStorage.getItem(KEY) === 'dark') apply('dark');

  // a navbar-gomb kattintása (delegált)
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a') : null;
    if (a && LABEL_RE.test(a.textContent)) { e.preventDefault(); window.kfgToggleTheme(); }
  });


  // ----------------------------------------------------------------------
  // Nyelvváltó (HU <-> EN) - szótáras szövegcsomópont-fordítás
  // ----------------------------------------------------------------------
  var LANG_KEY = 'kfg-lang';

  var T = {
    // menü
    'Áttekintő': 'Overview',
    'Vonal részletesen': 'Route details',
    'Összehasonlítás': 'Compare routes',
    'Térkép': 'Live map',
    'Elemzés': 'Analysis',
    'Naptár': 'Calendar',
    'Adatminőség': 'Data quality',
    'Funkciók': 'Features',
    'Push-értesítés bekapcsolása': 'Enable push notifications',
    'Sötét téma': 'Dark mode',
    'Világos téma': 'Light mode',
    // kezdőlap
    'Mai számok': 'Today at a glance',
    'Átlagos medián késés ma': 'Average median delay today',
    'Legrosszabb vonal ma': 'Worst route today',
    'Legjobb vonal ma': 'Best route today',
    'Adatgyűjtés állapota': 'Collector status',
    'Aktív járművek': 'Active vehicles',
    'Folyamatos rögzítés': 'Continuous recording',
    'Reggeli összefoglaló': 'Morning digest',
    'Tegnap összefoglalva': 'Yesterday summarized',
    'Szokatlanul rossz teljesítmény (utolsó órák)': 'Unusually poor performance (recent hours)',
    'Mai hálózati pontszám (átlag a választott vonalakon)': "Today's network score (avg of selected routes)",
    'Hálózati pontszám alakulása (naponként)': 'Network score trend (by day)',
    'Megbízhatósági pontszám vonalanként (ma)': 'Reliability score by route (today)',
    'Vonalankénti összesítés (ma)': 'Summary by route (today)',
    'Vonal': 'Route',
    'Megfigyelések (db)': 'Observations',
    'Járat-megfigyelések': 'Trip observations',
    'Átlagos medián késés (perc)': 'Avg median delay (min)',
    'Átlagos P90 késés (perc)': 'Avg P90 delay (min)',
    '>5 perc késés (%)': '>5 min delay (%)',
    'Napi átlag (%)': 'Daily avg (%)',
    'Órai >5 perc (%)': 'Hourly >5 min (%)',
    // vonal oldal
    'Válassz vonalat': 'Choose a route',
    'Indulási késés az óra folyamán (perc, medián - ma)': 'Departure delay by hour (min, median - today)',
    'Hol késnek a járatok? (ma, megállónként)': 'Where do trips delay? (today, by stop)',
    'Megálló': 'Stop',
    'Átlagos késés (perc)': 'Average delay (min)',
    '>5 perc (%)': '>5 min (%)',
    'Medián késés (perc)': 'Median delay (min)',
    'Járműkövetés szabályossága (15 perces ablakok)': 'Headway regularity (15-min windows)',
    'Követési idő': 'Headway',
    'Plusz várakozás (mp)': 'Extra wait (sec)',
    'CV (szabálytalanság)': 'CV (irregularity)',
    'Időablak': 'Time window',
    'Események': 'Events',
    // térkép
    'Térkép bevezető': 'About this map',
    'Járművek élőben (elmúlt 3 perc) és a megállók mai késése': 'Live vehicles (last 3 min) and today’s stop delays',
    'Megállók mai késéssel': 'Stops with today’s delay',
    'Járművek (élő)': 'Vehicles (live)',
    // elemzés
    'Mit és hogyan mérünk?': 'What and how we measure',
    'A 3 legmegbízhatóbb és a 3 legkevésbé megbízható vonal ma': 'The 3 most and 3 least reliable routes today',
    'Csoport': 'Group',
    'Pontszám': 'Score',
    'Medián késés (perc)': 'Median delay (min)',
    'Vonalak rangsora ma (reliability pontszám)': 'Route ranking today (reliability score)',
    'Előrejelzés': 'Forecast',
    'Hiányzó járatok': 'Missing trips',
    'Forecast pontosság': 'Forecast accuracy',
    'Eső vs késés': 'Rain vs delay',
    'Zavarok vs késés': 'Disruptions vs delay',
    'Óra típusa': 'Hour type',
    'Darab': 'Count',
    'Óra-megfigyelések': 'Hour observations',
    'Várt pontosság (%)': 'Expected accuracy (%)',
    'Tervezett': 'Scheduled',
    'Előzmény napok': 'History days',
    'Csapadék': 'Precipitation',
    // összehasonlítás
    'Válassz két vonalat az összevetéshez': 'Pick two routes to compare',
    'A vonal': 'Route A',
    'B vonal': 'Route B',
    'Indulási késés óránként ma (perc, medián - A vs B)': 'Hourly departure delay today (min, median - A vs B)',
    'Mai napi mutatók A vs B': "Today's metrics A vs B",
    'Mutató': 'Metric',
    'Hiányzó járatok (db)': 'Missing trips (count)',
    'Megbízhatósági pontszám': 'Reliability score',
    'Mai követési szabálytalanság (többletvárakozás + max CV)': "Today's headway irregularity (extra wait + max CV)",
    'Többletvárakozás (perc/utas)': 'Extra wait (min/passenger)',
    'Max CV (torlódás)': 'Max CV (bunching)',
    // naptár
    'Pontszám naptár': 'Score calendar',
    // adatminőség
    'Minőség bevezető': 'About this page',
    'Megszakítás nélküli adatrögzítés': 'Uninterrupted recording',
    'Eltelt idő megszakítás nélkül': 'Elapsed time without interruption',
    'A szakasz kezdete (budapesti idő)': 'Run started at (Budapest time)',
    'Másodperc + ezredmásodperc': 'Seconds + milliseconds',
    'Lekérdezések és sikeresség óránként': 'Requests and success by hour',
    'Óra': 'Hour',
    'Feed': 'Feed',
    'Lekérdezések': 'Requests',
    'Sikeres': 'Successful',
    'Hibás': 'Failed',
    'Perc lefedve': 'Minutes covered',
    'Átlagos méret (B)': 'Avg size (B)',
    'Megfigyelések óránként': 'Observations by hour',
    'Gyanús órák (kevés sikeres lekérdezés)': 'Suspicious hours (few successful requests)',
    'Külső API-k állapota': 'External API status',
    'Használt külső szolgáltatások működőképessége': 'Health of the external services we use',
    // funkciok
    'Funkciók bevezető': 'About this page',
    'Alapfunkciók': 'Core features',
    'Extrák és bővítések készültséggel': 'Extras and extensions with completion status',
    'Extrák': 'Extras',
    'Készültség': 'Completion',
    'Megjegyzés': 'Notes',
    'Státusz': 'Status',
    'Funkció': 'Feature',
    'Mutató': 'Metric',
    // általános
    'Típus': 'Type',
    'Hibás': 'Failed',
    'Folyamatossági bizonyíték': 'Continuity proof',
    'Élő térkép: járművek helyzete + megállónkénti késés': 'Live map: vehicle positions + delay by stop',
    'AI-asszisztens': 'AI assistant',
    'Napi automatikus összefoglaló': 'Automatic daily digest',
    'Vonal-összehasonlító oldal': 'Route comparison page',
    '✓ kész': '✓ done',
    '○ tervben (0%)': '○ planned (0%)'
  };

  function norm(s) { return (s || '').replace(/\s+/g, ' ').trim(); }

  function translate() {
    var lang = localStorage.getItem(LANG_KEY) || 'hu';
    var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
    var node;
    while ((node = walker.nextNode())) {
      var el = node.parentElement;
      if (!el || el.closest('script,style,textarea,input')) continue;
      var txt = norm(node.textContent);
      if (!txt) continue;
      if (lang === 'en') {
        if (T[txt] && el.dataset.kfgHu === undefined) {
          el.dataset.kfgHu = node.textContent;
          node.textContent = T[txt];
        }
      } else if (el.dataset.kfgHu !== undefined) {
        node.textContent = el.dataset.kfgHu;
        delete el.dataset.kfgHu;
      }
    }
    setBtnLabel();
  }

  function findBtn() {
    var as = document.querySelectorAll('a');
    for (var i = 0; i < as.length; i++) {
      var t = norm(as[i].textContent);
      if (t === 'EN' || t === 'HU' || t === 'English' || t === 'Magyar') return as[i];
    }
    return null;
  }

  function setBtnLabel() {
    var lang = localStorage.getItem(LANG_KEY) || 'hu';
    var a = findBtn();
    if (!a) return;
    var lab = a.querySelector('.t-Button-label') || a;
    lab.textContent = (lang === 'en') ? 'HU' : 'EN';
  }

  window.kfgSetLang = function (lang) {
    try { localStorage.setItem(LANG_KEY, lang); } catch (e) {}
    translate();
  };

  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a') : null;
    if (a) {
      var t = norm(a.textContent);
      if (t === 'EN' || t === 'HU') {
        e.preventDefault();
        window.kfgSetLang(t === 'EN' ? 'en' : 'hu');
      }
    }
  });

  // az alkalmazás betöltése után + a témaváltó felirata után is fordítunk
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', function () { setTimeout(translate, 300); setTimeout(translate, 1500); });
  } else {
    setTimeout(translate, 300);
    setTimeout(translate, 1500);
  }

})();
