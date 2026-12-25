# run1.sh <page> <script> <tag>
S=/private/tmp/claude-501/s/639538496144/scratchpad/ek1; cd $S
sed "s/PAGE/'$1'/" setup.py > s_x.py; resolve-run --who Q-EK1 --timeout 15 --wait 10 s_x.py >/dev/null; sleep 1
curl -s -X POST 127.0.0.1:8869/fn/record.app -d "{\"bundle\":\"com.blackmagic-design.DaVinciResolve\",\"out\":\"$S/live_$3.wav\",\"gain_db\":0,\"hold_voice\":false}" >/dev/null
macro ax-menu "Resolve" "Playback > Play Forward" | tail -1; sleep 1
resolve-run --who Q-EK1 --timeout 40 $2
macro ax-menu "Resolve" "Playback > Stop" | tail -1; curl -s -X POST 127.0.0.1:8869/fn/record.stop -d '{}' >/dev/null; sleep 2
python3 env.py live_$3.wav 45
