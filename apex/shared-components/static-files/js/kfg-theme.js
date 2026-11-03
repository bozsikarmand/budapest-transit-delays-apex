/* Késésfigyelő - világos/sötét téma váltó.
 * Látogatónként működik (localStorage), szerveroldali állapot nélkül:
 * a téma-stílus CSS-fájlját cseréli le (Iris <-> Vita-Dark).
 * A navbar-gomb felirata alapján találja meg a kattintható elemet. */
(function () {
  var KEY = 'kfg-theme';
  var LABEL_RE = /Sötét téma|Világos téma|Dark theme|Light theme/;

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
    var hu = /téma/.test(a.textContent);
    lab.textContent = (mode === 'dark')
      ? (hu ? 'Világos téma' : 'Light theme')
      : (hu ? 'Sötét téma' : 'Dark theme');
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
})();
