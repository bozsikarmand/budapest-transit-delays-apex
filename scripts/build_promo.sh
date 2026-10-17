#!/usr/bin/env bash
# ============================================================================
# build_promo.sh - Késésfigyelő promóvideó v2
# 1920x1080 @ 30fps, AI-hátterek (Pollinations, ingyenes) + valódi
# képernyőképek Ken Burns-szal, xfade átmenetekkel
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

FPS=30
FONT=/usr/share/fonts/liberation-sans-fonts/LiberationSans-Bold.ttf
FONT_R=/usr/share/fonts/liberation-sans-fonts/LiberationSans-Regular.ttf
OUT=media/kesesfigyelo_promo.mp4
TMP=media/tmp
mkdir -p "$TMP"

esc() { echo "${1//:/\\:}"; }

# AI-háttér: alsó 45px levágva (watermark), Ken Burns
bgscene() { # kep, hossz, cim, alcim, kimenet
  local img="$1" dur="$2" title="$3" sub="$4" out="$5"
  local frames=$(( dur * FPS ))
  local et es
  et=$(esc "$title"); es=$(esc "$sub")
  local fadeout; fadeout=$(echo "$dur - 0.8" | bc)
  ffmpeg -y -loglevel error -loop 1 -i "$img" -vf \
    "scale=1920:1125,crop=1920:1080:0:0,scale=2496:1404,zoompan=z='min(1.02+0.0005*on,1.18)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=${frames}:s=1920x1080:fps=${FPS},drawtext=fontfile=${FONT}:text='${et}':fontcolor=white:fontsize=108:x=(w-text_w)/2:y=(h-text_h)/2-80,drawtext=fontfile=${FONT_R}:text='${es}':fontcolor=white@0.92:fontsize=42:x=(w-text_w)/2:y=(h-text_h)/2+60,fade=t=in:st=0:d=0.8,fade=t=out:st=${fadeout}:d=0.8" \
    -t "$dur" -c:v mpeg4 -q:v 3 "$out"
}

# termékképernyő: Ken Burns + felirat
scene() { # kep, hossz, felirat, kimenet
  local img="$1" dur="$2" caption="$3" out="$4"
  local frames=$(( dur * FPS ))
  local ec; ec=$(esc "$caption")
  local fadeout; fadeout=$(echo "$dur - 0.7" | bc)
  ffmpeg -y -loglevel error -loop 1 -i "$img" -vf \
    "scale=2304:1296,zoompan=z='min(1.0+0.00045*on,1.14)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d=${frames}:s=1920x1080:fps=${FPS},drawtext=fontfile=${FONT}:text='${ec}':fontcolor=white:fontsize=40:x=60:y=h-120:box=1:boxcolor=black@0.55:boxborderw=18,fade=t=in:st=0:d=0.7,fade=t=out:st=${fadeout}:d=0.7" \
    -t "$dur" -c:v mpeg4 -q:v 3 "$out"
}

echo '== scenek =='
bgscene media/bg/title.jpg 7 "Késésfigyelő" "Mennyire megbízható a budapesti tömegközlekedés?" "$TMP/s01.mp4"
bgscene media/bg/tram.jpg  6 "Percenként mérik" "hol, mikor és mennyit késnek a járatok" "$TMP/s02.mp4"
scene media/shots/home.png    12 "Percenkénti gyűjtés 12 vonalon – KPI-k, riasztások, hálózati pontszám" "$TMP/s03.mp4"
scene media/shots/vonal.png   12 "Vonalankénti részletek – óránkénti késés, megállók, követési szabálytalanság" "$TMP/s04.mp4"
scene media/shots/terkep.png  13 "Élő térkép – a járművek helyzete és a késés a megállókban" "$TMP/s05.mp4"
scene media/shots/elemzes.png 12 "Elemzés – rangsor, hiányzó járatok, becslés-pontosság, előrejelzés" "$TMP/s06.mp4"
scene media/shots/ai.png       9 "MI-asszisztens – kérdezz a késésekről természetes nyelven" "$TMP/s07.mp4"
bgscene media/bg/outro.jpg 9 "Késésfigyelő" "Oracle APEX + Oracle Database 26ai · BKK OpenData (CC BY 4.0) · github.com/bozsikarmand/kesesfigyelo-apex" "$TMP/s08.mp4"

echo '== hang =='
ffmpeg -y -loglevel error \
  -f lavfi -i "sine=frequency=130.81:duration=80" \
  -f lavfi -i "sine=frequency=196.00:duration=80" \
  -f lavfi -i "sine=frequency=261.63:duration=80" \
  -f lavfi -i "sine=frequency=329.63:duration=80" \
  -filter_complex "[0:a]volume=0.04[a0];[1:a]volume=0.034[a1];[2:a]volume=0.026[a2];[3:a]volume=0.018[a3];[a0][a1][a2][a3]amix=inputs=4:normalize=0,afade=t=in:st=0:d=2.5,afade=t=out:st=76:d=4,aformat=sample_rates=44100:channel_layouts=stereo[a]" \
  -map "[a]" "$TMP/audio.m4a"

echo '== xfade osszeallitas =='
X=0.8
T1=$(echo "7 - $X" | bc)
T2=$(echo "6 - $X" | bc)
T3=$(echo "12 - $X" | bc)
T4=$(echo "12 - $X" | bc)
T5=$(echo "13 - $X" | bc)
T6=$(echo "12 - $X" | bc)
T7=$(echo "9 - $X" | bc)

ffmpeg -y -loglevel error -i "$TMP/s01.mp4" -i "$TMP/s02.mp4" -i "$TMP/s03.mp4" -i "$TMP/s04.mp4" -i "$TMP/s05.mp4" -i "$TMP/s06.mp4" -i "$TMP/s07.mp4" -i "$TMP/s08.mp4" -i "$TMP/audio.m4a" -filter_complex "
[0:v][1:v]xfade=transition=fade:duration=${X}:offset=${T1}[x1];
[x1][2:v]xfade=transition=fade:duration=${X}:offset=$(echo "$T1+$T2" | bc)[x2];
[x2][3:v]xfade=transition=fade:duration=${X}:offset=$(echo "$T1+$T2+$T3" | bc)[x3];
[x3][4:v]xfade=transition=fade:duration=${X}:offset=$(echo "$T1+$T2+$T3+$T4" | bc)[x4];
[x4][5:v]xfade=transition=fade:duration=${X}:offset=$(echo "$T1+$T2+$T3+$T4+$T5" | bc)[x5];
[x5][6:v]xfade=transition=fade:duration=${X}:offset=$(echo "$T1+$T2+$T3+$T4+$T5+$T6" | bc)[x6];
[x6][7:v]xfade=transition=fade:duration=${X}:offset=$(echo "$T1+$T2+$T3+$T4+$T5+$T6+$T7" | bc)[v];
[8:a]acopy[a]" \
  -map "[v]" -map "[a]" -c:v mpeg4 -q:v 3 -c:a aac -b:a 128k -shortest -movflags +faststart "$OUT"

echo "KESZ: $OUT ($(du -h "$OUT" | cut -f1))"
ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1 "$OUT"
