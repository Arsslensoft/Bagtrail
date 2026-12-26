#!/usr/bin/env bash
# Trains both models on a Colab T4, with Google's colab command. It makes a
# session of its own, named bagtrail-models, and touches no other.
#
#   ml/colab.sh start    # a T4, our files on it, and both runs begun
#   ml/colab.sh mind     # keeps it going to the end; leave this running
#   ml/colab.sh look     # how far they are
#   ml/colab.sh fetch    # what they made, into ml/build/run/
#   ml/colab.sh stop     # gives the machine back
#
# It takes some seven hours. What goes up is this folder's lists and scripts,
# the dev names and the app's photo model: nothing of a traveller's, and
# never the test names.
#
# Colab takes a machine back some twenty minutes after the last call to it,
# whatever runs there, and downloads don't count. So "mind" calls it every
# minute. If the machine is gone all the same, "mind" starts another, which
# goes on from what was saved in ml/build/run/. Empty that folder before a run
# that is to begin afresh.
set -euo pipefail
cd "$(dirname "$0")"
name=bagtrail-models
state=${COLAB_STATE:-build/colab.json}
saved=build/run
key=$PWD/build/colab_key
mkdir -p "$saved"
[ -e "$key" ] || ssh-keygen -q -t ed25519 -N '' -C "$name" -f "$key"
unset SSH_AUTH_SOCK

# Each is written whole and then given its name, but for the two lists, which
# only grow.
results=(generated.jsonl generated.tsv generated.done teacher_0.npz teacher_1.npz student.npz names.done
  work/test_scores.npy work/train_scores.npy 'work/photo_model_*.keras' work/things.weights.h5 work/things.tflite
  photos.done
  names.log collect.log photos.log photos.tar)

c() { colab --config "$state" "$@"; }
# Colab lets in one connection at a time, so they take turns.
on() { timeout "$1" flock -o "$state.lock" colab --config "$state" ssh -s "$name" -i "$key" -- "$2"; }
say() { echo "$(date '+%F %H:%M') $*"; }

# A file from there, in pieces. What came before a connection dropped stays,
# for the next try to go on from.
pull() {
  local far=$1 near=$saved/$(basename "$1") size=$2 at=0 last=-1 tries=0
  [ "$size" -gt 33554432 ] && [ -e "$near.part" ] || : >"$near.part"
  while at=$(stat -c %s "$near.part") && [ "$at" -lt "$size" ]; do
    if [ "$at" -gt "$last" ]; then tries=0; else tries=$((tries + 1)) && sleep 5; fi
    [ "$tries" -lt 5 ] || return 1
    last=$at
    on 120 "tail -c +$((at + 1)) '$far' | head -c $((size - at < 33554432 ? size - at : 33554432))" </dev/null >>"$near.part" 2>/dev/null || true
  done
  # Of another file, if it is longer.
  if [ "$at" = "$size" ]; then mv "$near.part" "$near"; else rm "$near.part" && return 1; fi
}

push() {
  local near=$1 far=$2 size at
  size=$(stat -c %s "$near")
  on 60 "mkdir -p '$(dirname "$far")' && rm -f '$far.part' && touch '$far.part'" </dev/null >/dev/null 2>&1 || return 1
  for ((at = 0; at < size; at += 33554432)); do
    dd if="$near" bs=33554432 skip=$((at / 33554432)) count=1 status=none | on 180 "cat >>'$far.part'" >/dev/null 2>&1 || return 1
  done
  on 60 "[ \$(stat -c %s '$far.part') = $size ] && mv '$far.part' '$far' && echo whole" </dev/null 2>/dev/null | grep -q whole
}

# What is there and not yet here, or longer by now.
fetch() {
  local far size here list
  list=$(on 60 "cd /content && stat -c '%s %n' ${results[*]} 2>/dev/null; true" </dev/null 2>/dev/null | tr -d '\r' | grep -E '^[0-9]+ [a-z]') || return 0
  while read -r size far; do
    here=$(stat -c %s "$saved/$(basename "$far")" 2>/dev/null || echo none)
    [ "$here" = "$size" ] && continue
    if [ "$size" = 0 ]; then : >"$saved/$(basename "$far")"; else pull "/content/$far" "$size" || { say "$far did not come whole"; continue; }; fi
    case $far in
    *.log | generated.jsonl | generated.tsv) ;;
    work/photo_model_*) find "$saved" -name 'photo_model_*.keras' ! -name "$(basename "$far")" -delete ;;&
    *) say "saved $far ($((size / 1000000)) MB)" ;;
    esac
  done <<<"$list"
}

# Whether the run is there: running, over, or no answer.
pulse() { on 45 'pgrep -f "[b]ash /content/run.sh|[b]ash run.sh" >/dev/null && echo running || echo over' </dev/null 2>/dev/null | tr -d '\r' | grep -xE 'running|over' || echo silent; }

start() {
  c sessions 2>/dev/null | grep -qF "[$name]" || c new -s "$name" --gpu T4 || return 1
  on 60 'nvidia-smi --query-gpu=name,memory.total --format=csv,noheader; nproc; free -g | sed -n 2p' </dev/null 2>/dev/null || return 1
  [ "$(pulse)" != running ] || { say "The run is already going."; return 0; }
  python3 names.py
  tar -czf build/up.tgz -C .. --exclude='*/__pycache__' \
    ml/names.py ml/reader.py ml/generate.py ml/train.py ml/build/names.tsv ml/eval.tsv ml/eval/dev.tsv ml/photos \
    mobile/lib/features/customs/traits.dart mobile/assets/models/things.tflite
  push build/up.tgz /content/up.tgz || return 1
  local file far there
  there=$(on 60 "cd /content && stat -c '%s %n' ${results[*]} 2>/dev/null; true" </dev/null 2>/dev/null | tr -d '\r')
  for far in "${results[@]}"; do
    for file in "$saved"/$(basename "$far"); do
      case $file in *.log | *.part | *'*'*) continue ;; esac
      [ -e "$file" ] || continue
      # The same machine may still have it.
      ! grep -qxF "$(stat -c %s "$file") $(dirname "$far" | sed 's,^\.$,,;s,.$,&/,')$(basename "$file")" <<<"$there" || continue
      # Gigabytes, which needn't keep the names waiting.
      [ "$far" != photos.tar ] || { on 60 'touch /content/photos.coming' </dev/null; continue; }
      push "$file" "/content/$(dirname "$far")/$(basename "$file")" || return 1
      say "put back $(basename "$file")"
    done
  done
  cat >build/run.sh <<'RUN'
cd /content && mkdir -p bagtrail work && tar -xzf up.tgz -C bagtrail && cd bagtrail/ml
# The names: write, read, teach. The photos are fetched meanwhile, which
# needs no GPU, and wait for it to be free.
{
  while [ -e /content/photos.coming ] && [ ! -e /content/photos.tar ]; do sleep 20; done
  if [ -e /content/photos.tar ] && [ -e /content/collect.done ]; then
    : # Unpacked before.
  elif [ -e /content/photos.tar ]; then
    tar -xf /content/photos.tar -C /content/work && touch /content/collect.done
  else
    cd photos && python3 collect.py --work /content/work >/content/collect.log 2>&1 && touch /content/collect.done &&
      tar -cf /content/photos.part -C /content/work test train test.tsv train.tsv && mv /content/photos.part /content/photos.tar
  fi
} &
photos=$!
if [ ! -e /content/names.done ]; then
  if [ ! -e /content/generated.done ]; then
    # vLLM is built for CUDA 13 by now; 0.19.0 is one for the 12.8 of older
    # Colab machines. In a place of its own, since it brings its own PyTorch.
    pip -q install uv && { [ -e /content/vllm/bin/python ] || uv venv -q --python 3.12 /content/vllm; }
    cuda=$(nvidia-smi | grep -oP 'CUDA Version: \K\d+')
    for version in $([ "$cuda" -ge 13 ] && echo vllm) vllm==0.19.0; do
      uv pip install -q -p /content/vllm "$version" && /content/vllm/bin/python -c 'import torch, vllm; torch.zeros(1).cuda()' && break
    done
    /content/vllm/bin/python generate.py --minutes 60 --out /content/generated.tsv && touch /content/generated.done
  fi
  if [ -e /content/generated.done ]; then
    python3 train.py --generated /content/generated.tsv --out /content/student.npz && touch /content/names.done
  fi
fi >/content/names.log 2>&1
while kill -0 $photos 2>/dev/null && [ ! -e /content/collect.done ]; do sleep 20; done
[ -e /content/collect.done ] || exit 1
if [ ! -e /content/photos.done ]; then
  cd photos && python3 look.py --work /content/work &&
    python3 train.py --work /content/work --before /content/bagtrail/mobile/assets/models/things.tflite &&
    touch /content/photos.done
fi >/content/photos.log 2>&1
RUN
  push build/run.sh /content/run.sh || return 1
  on 60 'cd /content; setsid nohup bash /content/run.sh >run.log 2>&1 </dev/null & sleep 1; echo begun' </dev/null 2>/dev/null || return 1
  if [ -e "$saved/photos.tar" ] && on 60 'test -e /content/photos.coming' </dev/null; then
    if push "$saved/photos.tar" /content/photos.tar; then say "put back photos.tar"; else on 60 'rm /content/photos.coming' </dev/null || true; fi
  fi
}

mind() {
  local silent=0 starts=0 turn
  for ((turn = 0; ; turn++)); do
    case $(pulse) in
    running)
      silent=0
      [ $((turn % 3)) -ne 0 ] || fetch
      ;;
    over)
      fetch
      say "The run is over: $(cd "$saved" && ls names.done photos.done 2>/dev/null | tr '\n' ' ')"
      return 0
      ;;
    *)
      silent=$((silent + 1))
      # Gone only when Colab says so: this end may be what is offline.
      if [ "$silent" -ge 3 ] && list=$(c sessions 2>&1) && ! grep -qF "[$name]" <<<"$list"; then
        [ "$starts" -lt 8 ] || { say "Cut off too often; giving up."; return 1; }
        say "CUT OFF. Starting another machine."
        rm -f "$saved"/*.part
        if start; then starts=$((starts + 1)) silent=0 && say "Going on."; else say "It did not start; trying again."; fi
      fi
      ;;
    esac
    sleep 60
  done
}

case ${1:-} in
start) start ;;
mind) mind ;;
look)
  fetch
  for log in names collect photos; do
    [ -s "$saved/$log.log" ] || continue
    echo "== $log" && tr '\r' '\n' <"$saved/$log.log" | { grep -v '^\s*$' || true; } | tail -n 5 | cut -c1-200
  done
  ;;
fetch) fetch ;;
stop) c stop -s "$name" ;;
*) sed -n '2,19p' "$0" && exit 2 ;;
esac
