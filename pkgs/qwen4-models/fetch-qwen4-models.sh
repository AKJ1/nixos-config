#!/usr/bin/env bash
set -euo pipefail
umask 0027

model_dir="${MODEL_DIR:-/var/lib/llama-cpp/models}"
base_url="https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main"

model_name="Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf"
model_size=16613949728
model_sha="4177fa7433d4f4d98a079d2520ae85316151ed883b2a2f2fd1ab05d18c2d73c6"

ngram_name="ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf"
ngram_size=21760487616
ngram_sha="537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e"

shard2_name="Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00002-of-00002.gguf"

verify() {
  local file=$1 sha=$2
  [ -f "$file" ] && [ "$(sha256sum "$file" | cut -d' ' -f1)" = "$sha" ]
}

# Hash 16-22 GB files only once. A .ok marker next to an intact file lets later
# boots skip the full read; size is still checked, and a missing/corrupt file
# falls back to hashing or a fresh download.
ok() {
  local file=$1 sha=$2 size=$3
  [ -f "$file" ] || return 1
  [ "$(stat -c%s "$file")" -eq "$size" ] || return 1
  if [ -f "$file.ok" ]; then
    return 0
  fi
  verify "$file" "$sha" && touch "$file.ok"
}

fetch() {
  local url=$1 dest=$2 sha=$3 size=$4 part="${2}.part"

  if ok "$dest" "$sha" "$size"; then
    echo "already present: $dest"
    return 0
  fi

  # A stale/incomplete destination is never useful; the .part file is what
  # curl resumes from.
  rm -f "$dest" "$dest.ok"

  local attempt
  for attempt in 1 2 3; do
    echo "downloading $dest (attempt $attempt)"
    if curl \
      --fail \
      --location \
      --retry 10 \
      --retry-delay 10 \
      --retry-all-errors \
      --continue-at - \
      --output "$part" \
      "$url"; then
      if [ "$(stat -c%s "$part")" -eq "$size" ] && verify "$part" "$sha"; then
        mv "$part" "$dest"
        touch "$dest.ok"
        echo "downloaded: $dest"
        return 0
      fi
      echo "checksum or size mismatch for $part" >&2
    else
      echo "curl failed for $dest" >&2
    fi
    rm -f "$part"
    sleep 5
  done

  echo "failed to download $dest" >&2
  return 1
}

mkdir -p "$model_dir/ngram"

required=0
ok "$model_dir/$model_name" "$model_sha" "$model_size" || required=$((required + model_size))
ok "$model_dir/$ngram_name" "$ngram_sha" "$ngram_size" || required=$((required + ngram_size))

avail=$(df --output=avail -B1 "$model_dir" | tail -n1 | tr -d ' ')
if [ "$avail" -lt "$required" ]; then
  echo "not enough free space in $model_dir: need $required bytes, have $avail" >&2
  exit 1
fi

fetch "$base_url/$model_name" "$model_dir/$model_name" "$model_sha" "$model_size"
fetch "$base_url/$ngram_name" "$model_dir/$ngram_name" "$ngram_sha" "$ngram_size"

# llama.cpp loads the n-gram table as the model's second split file.
ln -sfn "$ngram_name" "$model_dir/$shard2_name"
echo "ready: $model_dir/$model_name"
