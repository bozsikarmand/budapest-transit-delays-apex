import asyncio, edge_tts

LINES = [
    ("n1", "Késésfigyelő. Mennyire megbízható a budapesti tömegközlekedés?"),
    ("n2", "Percenként, megszakítás nélkül gyűjtjük az adatokat a BKK nyílt rendszeréből. Tizenkét vonalon, minden járműről."),
    ("n3", "Vonalanként, óránként, megállónként. Látjuk, hol és mennyit késnek a járatok."),
    ("n4", "Élő térképen követhető minden jármű, és az is, hogy a késés hol halmozódik."),
    ("n5", "Elemzések: megbízhatósági rangsor, hiányzó járatok, a FUTÁR becslések pontossága. Sőt, az időjárás hatása is."),
    ("n6", "És kérdezhetsz is. A beépített mesterséges intelligencia magyarul, az élő adatokból válaszol."),
    ("n7", "Késésfigyelő. Oracle APEX és Oracle Database huszonhattal, a BKK nyílt adataira épülve. Próbáld ki!"),
]

async def main():
    for name, text in LINES:
        c = edge_tts.Communicate(text, "hu-HU-NoemiNeural", rate="+0%")
        await c.save(f"media/narr/{name}.mp3")
        print("kesz:", name)

import os
os.makedirs("media/narr", exist_ok=True)
asyncio.run(main())
