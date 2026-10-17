from playwright.sync_api import sync_playwright
import time, re

BASE = 'http://localhost:8181/ords/r/kfg/kesfig'
PAGES = [('home', '/', 4.0), ('vonal', '/vonal', 4.0), ('terkep', '/terkep', 6.0),
         ('elemzes', '/elemzes', 4.0), ('minoseg', '/minoseg', 3.5)]
with sync_playwright() as p:
    b = p.chromium.launch()
    pg = b.new_page(viewport={'width': 1600, 'height': 900})
    for name, path, wait in PAGES:
        pg.goto(BASE + path, wait_until='networkidle')
        time.sleep(wait)
        m = re.search(r'session=(\d+)', pg.url)
        if m:
            sess = m.group(1)
            pg.goto(f'{BASE}{path}?session={sess}', wait_until='networkidle')
            time.sleep(1.5)
        pg.screenshot(path=f'media/shots/{name}.png')
        print('kesz:', name, '->', pg.url[:80])
    b.close()
