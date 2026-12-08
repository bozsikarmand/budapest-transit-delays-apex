#!/usr/bin/env python3
"""Késésfigyelő promóvideó v3 - AI klippek (Replicate) + valódi képernyőképek
+ magyar narráció (edge-tts). Két lépés: scene-ek -> xfade + hang."""
import json, os, subprocess, sys, tempfile

from static_ffmpeg.run import get_or_fetch_platform_executables_else_raise
FF, FFPROBE = get_or_fetch_platform_executables_else_raise()

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
FPS = 30
FONT = "/usr/share/fonts/liberation-sans-fonts/LiberationSans-Bold.ttf"
TMP = "media/tmp"
os.makedirs(TMP, exist_ok=True)

def run(cmd):
    cmd[0] = FF
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        for i, a in enumerate(cmd):
            if a.startswith("[0:v]"):
                open("/tmp/opencode/fc_debug.txt", "w").write(a)
        print("FFMPEG-HIBA:", " ".join(cmd)[:200]); print(r.stderr[-800:]); sys.exit(1)
    return r

def dur(f):
    r = subprocess.run([FFPROBE, "-v", "error", "-show_entries", "format=duration",
                        "-of", "csv=p=0", f], capture_output=True, text=True)
    return float(r.stdout.strip())

# Narráció mondatok (felirathoz is)
NARR = [
    "Késésfigyelő. Mennyire megbízható a budapesti tömegközlekedés?",
    "Percenként gyűjtjük az adatokat a BKK nyílt rendszeréből. Tizenkét vonalon, minden járműről.",
    "Vonalanként, óránként, megállónként. Látjuk, hol és mennyit késnek a járatok.",
    "Élő térképen követhető minden jármű, és az is, hogy a késés hol halmozódik.",
    "Elemzések: megbízhatósági rangsor, hiányzó járatok, a FUTÁR becslések pontossága. Sőt, az időjárás hatása is.",
    "És kérdezhetsz is. A beépített mesterséges intelligencia magyarul, az élő adatokból válaszol.",
    "Késésfigyelő. Oracle APEX és Oracle Database huszonhattal, a BKK nyílt adataira épülve. Próbáld ki!",
]

# ---- 1) scene-idok a narracio hosszabol ----
nd = [dur(f"media/narr/n{i}.mp3") for i in range(1, 8)]
X = 0.8          # xfade hossz
LEAD = 0.3       # beszed a scene eleje utan ennyivel indul
TAIL = 0.9       # beszed vege utan ennyi meg scene
SD = [round(n + LEAD + TAIL, 1) for n in nd]  # scene hosszak
TOTAL = round(sum(SD) - X * 6, 1)
print(f"scene hosszak: {SD}, videó: {TOTAL}s")

def png_scene(png, out, d, zoom_dir=1):
    frames = int(d * FPS)
    z0, z1 = (1.0, 1.13) if zoom_dir > 0 else (1.13, 1.0)
    run(["ffmpeg", "-y", "-loglevel", "error", "-loop", "1", "-i", png, "-vf",
         f"scale=2304:1296,zoompan=z='{z0}+{abs(z1-z0)}*on/{frames}':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d={frames}:s=1920x1080:fps={FPS},setsar=1",
         "-t", str(d), "-c:v", "libx264", "-crf", "19", "-preset", "medium", out])

def clip_scene(clips, out, d, overlay=None):
    """1-2 mp4 clipbol scene pontos d hosszal (+ opc. szoveg overlay)."""
    if len(clips) == 1:
        vf = f"scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,tpad=stop_mode=clone:stop={d},setsar=1"
        src = ["-i", clips[0]]
    else:
        # ketto xfade-fel
        run(["ffmpeg", "-y", "-loglevel", "error", "-i", clips[0], "-i", clips[1],
             "-filter_complex",
             "[0:v]scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,setsar=1[v0];"
             "[1:v]scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,setsar=1[v1];"
             f"[v0][v1]xfade=transition=fade:duration={X}:offset=4.6[x]",
             "-map", "[x]", "-t", "11", "-c:v", "libx264", "-crf", "19", "-preset", "medium", f"{TMP}/pair.mp4"])
        clips = [f"{TMP}/pair.mp4"]
        vf = f"tpad=stop_mode=clone:stop={d},setsar=1"
        src = ["-i", clips[0]]
    if overlay:
        t, sub = overlay
        et = t.replace(":", "\\:"); es = sub.replace(":", "\\:")
        _lines = sub.splitlines()
        for _k, _l in enumerate(_lines):
            _lf = f"{out}.ov{_k}.txt"
            open(_lf, "w", encoding="utf-8").write(_l)
            vf += (f",drawtext=fontfile={FONT}:textfile={_lf}:fontcolor=white@0.95:fontsize=42:"
                   f"x=(w-text_w)/2:y=(h-text_h)/2+10+{_k}*58")
    run(["ffmpeg", "-y", "-loglevel", "error"] + src + ["-vf", vf, "-t", str(d),
         "-c:v", "libx264", "-crf", "19", "-preset", "medium", out])

print("== scene-ek ==")
clip_scene(["media/clips/c01.mp4"], f"{TMP}/s1.mp4", SD[0])
clip_scene(["media/clips/c02.mp4", "media/clips/c04.mp4"], f"{TMP}/s2.mp4", SD[1])
png_scene("media/shots/home.png",    f"{TMP}/s3.mp4", SD[2])
png_scene("media/shots/terkep.png",  f"{TMP}/s4.mp4", SD[3])
png_scene("media/shots/elemzes.png", f"{TMP}/s5.mp4", SD[4])
png_scene("media/shots/ai.png",      f"{TMP}/s6.mp4", SD[5], zoom_dir=-1)
clip_scene(["media/clips/c08.mp4", "media/clips/c05.mp4"], f"{TMP}/s7.mp4", SD[6],
           overlay=("Késésfigyelő", "Oracle APEX + Oracle Database 26ai" + chr(183) + " BKK OpenData (CC BY 4.0)" + chr(10) + "github.com/bozsikarmand/budapest-transit-delays-apex"))

# ---- 2) hang: narracio idozitve + ambient zene ----
print("== hang ==")
starts = []
t = 0.0
for i, d in enumerate(SD):
    starts.append(round(t + LEAD, 2))
    t += d - X
A = []
for i in range(7):
    ms = int(starts[i] * 1000)
    A.append(f"[{i}:a]adelay={ms}|{ms}[v{i}]")
mix = ";".join(A) + ";" + "".join(f"[v{i}]" for i in range(7)) + f"amix=inputs=7:normalize=0,apad=whole_dur={TOTAL}[vo]"
run(["ffmpeg", "-y", "-loglevel", "error"] +
    sum([["-i", f"media/narr/n{i}.mp3"] for i in range(1, 8)], []) +
    ["-filter_complex", mix, "-map", "[vo]", f"{TMP}/vo.wav"])
run(["ffmpeg", "-y", "-loglevel", "error",
     "-f", "lavfi", "-i", f"sine=frequency=130.81:duration={TOTAL}",
     "-f", "lavfi", "-i", f"sine=frequency=196:duration={TOTAL}",
     "-f", "lavfi", "-i", f"sine=frequency=261.63:duration={TOTAL}",
     "-filter_complex",
     "[0:a]volume=0.035[a0];[1:a]volume=0.028[a1];[2:a]volume=0.022[a2];"
     f"[a0][a1][a2]amix=inputs=3:normalize=0,afade=t=in:st=0:d=2,afade=t=out:st={TOTAL-4}:d=4[m]",
     "-map", "[m]", f"{TMP}/music.m4a"])
run(["ffmpeg", "-y", "-loglevel", "error", "-i", f"{TMP}/vo.wav", "-i", f"{TMP}/music.m4a",
     "-filter_complex", "[0:a]volume=1.0[vo];[1:a]volume=0.6[mu];[vo][mu]amix=inputs=2:normalize=0,"
     f"aformat=sample_rates=44100:channel_layouts=stereo,atrim=0:{TOTAL}[a]",
     "-map", "[a]", f"{TMP}/audio.m4a"])

# ---- 3) felirat-fajlok + progressziv xfade (NLE-mod) ----
print("== vágás ==")
import textwrap
subs = []
for i, line in enumerate(NARR):
    fn = f"{TMP}/sub{i}.txt"
    open(fn, "w", encoding="utf-8").write(chr(10).join(textwrap.wrap(line, 44)))
    subs.append(fn)

cur = f"{TMP}/s1.mp4"
for i in range(1, 7):
    a_dur = dur(cur)
    o = round(a_dur - X - 0.1, 2)
    out = f"{TMP}/xf{i}.mp4"
    run([FF, "-y", "-loglevel", "error", "-i", cur, "-i", f"{TMP}/s{i+1}.mp4",
         "-filter_complex",
         "[0:v]fps=30,format=yuv420p,setsar=1,settb=AVTB[a];"
         "[1:v]fps=30,format=yuv420p,setsar=1,settb=AVTB[b];"
         f"[a][b]xfade=transition=fade:duration={X}:offset={o}[v]",
         "-map", "[v]", "-c:v", "libx264", "-crf", "18", "-preset", "medium", out])
    cur = out
VTOT = dur(cur)
print("osszevagva:", VTOT)

caps = []
for i, fn in enumerate(subs):
    s0 = round(starts[i] - LEAD + 0.15, 2)
    s1_ = round(starts[i] + nd[i] + 0.05, 2)
    for k, _ln in enumerate(open(fn, encoding="utf-8").read().splitlines()):
        lfn = f"{TMP}/sub{i}_{k}.txt"
        open(lfn, "w", encoding="utf-8").write(_ln)
        caps.append(f"drawtext=fontfile={FONT}:textfile={lfn}:fontcolor=white:fontsize=34:"
                    f"x=(w-text_w)/2:y=h-250+{k}*52:box=1:boxcolor=black@0.55:boxborderw=12:"
                    f"enable='between(t,{s0},{s1_})'")
run([FF, "-y", "-loglevel", "error", "-i", cur, "-i", f"{TMP}/audio.m4a",
     "-vf", ",".join(caps), "-map", "0:v", "-map", "1:a",
     "-c:v", "libx264", "-crf", "20", "-preset", "medium", "-pix_fmt", "yuv420p",
     "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart",
     "media/kesesfigyelo_promo.mp4"])
print("KESZ: media/kesesfigyelo_promo.mp4", os.path.getsize("media/kesesfigyelo_promo.mp4") // 1048576, "MB")