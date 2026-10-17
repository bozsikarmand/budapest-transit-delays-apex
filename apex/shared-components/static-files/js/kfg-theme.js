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
    var link = findStylesheet();
    if (link) {
      var href = link.getAttribute('href');
      href = (mode === 'dark')
        ? href.replace(/Iris\.min\.css/, 'Vita-Dark.min.css')
        : href.replace(/Vita-Dark\.min\.css/, 'Iris.min.css');
      if (href !== link.getAttribute('href')) link.setAttribute('href', href);
    }
    if (findNavButton()) setLabel(mode);
    else document.addEventListener('DOMContentLoaded', function () { setLabel(mode); });
  }

  window.kfgToggleTheme = function () {
    var next = (localStorage.getItem(KEY) === 'dark') ? 'light' : 'dark';
    try { localStorage.setItem(KEY, next); } catch (e) {}
    apply(next);
  };

  // betöltéskor a mentett választás visszaállítása
  if (localStorage.getItem(KEY) === 'dark') apply('dark');

  // a navbar-gomb kattintása (delegált)
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a') : null;
    if (a && LABEL_RE.test(a.textContent)) { e.preventDefault(); window.kfgToggleTheme(); }
  });
})();
