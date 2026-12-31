#!/bin/bash
# SysMem probe for vm.sysmem.
# Prints exactly one JSON line so the QML widget can JSON.parse it:
#   {"ram_used_mb":1234,"ram_total_mb":31319,"vram_used_mb":6600,"vram_total_mb":8176,
#    "swaps":[{"name":"/dev/zram0","type":"zram","size_mb":8192,"used_mb":11}],
#    "top_procs":[{"pid":1234,"comm":"firefox","rss_mb":682}]}
# vram_* are omitted when no readable amdgpu card exists; swaps/top_procs may be empty.
mem_total=$(awk '/^MemTotal:/ { print int($2 / 1024) }' /proc/meminfo)
mem_avail=$(awk '/^MemAvailable:/ { print int($2 / 1024) }' /proc/meminfo)
ram_used=$((mem_total - mem_avail))

vram_json=""
for card in /sys/class/drm/card*; do
  [[ $(cat "$card/device/vendor" 2>/dev/null) == "0x1002" ]] || continue
  total=$(cat "$card/device/mem_info_vram_total" 2>/dev/null)
  used=$(cat "$card/device/mem_info_vram_used" 2>/dev/null)
  if [[ $total =~ ^[0-9]+$ && $used =~ ^[0-9]+$ ]]; then
    vram_json=$(printf ',"vram_used_mb":%d,"vram_total_mb":%d' $(((used + 524288) / 1048576)) $(((total + 524288) / 1048576)))
    break
  fi
done

swaps_json=""
while read -r name type size used prio; do
  [[ -z "$name" || "$name" == "Filename" ]] && continue
  [[ $size =~ ^[0-9]+$ && $used =~ ^[0-9]+$ ]] || continue
  kind="$type"
  [[ "$name" == *zram* ]] && kind="zram"
  esc_name=${name//\\/\\\\}
  esc_name=${esc_name//\"/\\\"}
  entry=$(printf '{"name":"%s","type":"%s","size_mb":%d,"used_mb":%d}' "$esc_name" "$kind" $(((size + 512) / 1024)) $(((used + 512) / 1024)))
  swaps_json+="${swaps_json:+,}$entry"
done < /proc/swaps

procs_json=$(ps -eo pid=,rss=,comm= --sort=-rss 2>/dev/null | head -n 5 | awk '
  function esc(s) {
    gsub(/\\/, "\\\\", s)
    gsub(/"/, "\\\"", s)
    return s
  }
  {
    pid = $1
    rss = $2
    $1 = ""
    $2 = ""
    sub(/^[ \t]+/, "")
    sub(/[ \t]+$/, "")
    comm = $0
    printf "%s{\"pid\":%d,\"comm\":\"%s\",\"rss_mb\":%d}", (NR > 1 ? "," : ""), pid, esc(comm), int((rss + 512) / 1024)
  }')

printf '{"ram_used_mb":%d,"ram_total_mb":%d%s,"swaps":[%s],"top_procs":[%s]}\n' "$ram_used" "$mem_total" "$vram_json" "$swaps_json" "$procs_json"
