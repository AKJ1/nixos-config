#!/usr/bin/env bash
set -euo pipefail
umask 0027

model_dir="${MODEL_DIR:-/var/lib/llama-cpp/models}/avalon"
base_url="https://huggingface.co/freriadoc/Qwen4-35B-A3B-Avalon-GGUF/resolve/main"

# Avalon-only repack: the routed experts use Avalon's own IQ4_K / IQ5_K /
# IQ6_K type ids and packed expert layout, so stock llama.cpp rejects these
# files. The third shard is the PLE table (Q5_1); the MTP head is the draft
# model for speculative decoding (`--spec-type draft-mtp`). Sizes and SHA-256
# come from the Hugging Face LFS metadata.
files=(
  "Qwen4-35B-A3B-Avalon-IQ4K-00001-of-00003.gguf 12340568928 2e9644dc3cd7629db3f4fcd24d8fbf3fb518a328f76fe1666a1e408ddb827536"
  "Qwen4-35B-A3B-Avalon-IQ4K-00002-of-00003.gguf 11427773088 aaec236692a2e0cc322d3a085ad9cb90e96f9fcd55b33a372003665d066cf111"
  "Qwen4-35B-A3B-Avalon-IQ4K-00003-of-00003.gguf 15360344256 64f04f06dd21fc75b09204a581c1026139f8cc99361e0a4e12ab426367155c8f"
  "MTP/mtp-Qwen4-35B-A3B-shared-Q8_0.gguf 926117632 f2dfb3d4d82b4c588977668d2aad666499a03c26b95282608bf66489fd3d78a3"
)

verify() {
  local file=$1 sha=$2
  [ -f "$file" ] && [ "$(sha256sum "$file" | cut -d' ' -f1)" = "$sha" ]
}

# Hash 12-15 GB files only once. A .ok marker next to an intact file lets later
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
  local name=$1 sha=$2 size=$3
  local dest="$model_dir/$name" part="$model_dir/$name.part"

  # The MTP head lives in a subdirectory.
  mkdir -p "$(dirname "$dest")"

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
      "$base_url/$name"; then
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

mkdir -p "$model_dir"

required=0
for entry in "${files[@]}"; do
  read -r name size sha <<< "$entry"
  ok "$model_dir/$name" "$sha" "$size" || required=$((required + size))
done

avail=$(df --output=avail -B1 "$model_dir" | tail -n1 | tr -d ' ')
if [ "$avail" -lt "$required" ]; then
  echo "not enough free space in $model_dir: need $required bytes, have $avail" >&2
  exit 1
fi

for entry in "${files[@]}"; do
  read -r name size sha <<< "$entry"
  fetch "$name" "$sha" "$size"
done

echo "ready: $model_dir/Qwen4-35B-A3B-Avalon-IQ4K-00001-of-00003.gguf"
