#!/usr/bin/env bash
# Gdzie siedzi pamięć działającego whatevr-kde. Uruchom przy otwartej aplikacji:
#   bash tools/mem-report.sh            -> wypisuje i zapisuje do mem-report.txt
# Bez roota, czyta tylko /proc tego procesu.
set -uo pipefail
P="$(pgrep -xo whatevr-kde)" || { echo "whatevr-kde nie działa" >&2; exit 1; }
out="$(dirname "$0")/../mem-report.txt"
{
echo "== whatevr-kde pid $P, $(date '+%F %T')"
echo "wersja: $(whatevr-kde --version 2>/dev/null | head -1)"
echo
echo "== podsumowanie (MiB)"
awk '/^(Rss|Pss|Pss_Anon|Pss_File|Pss_Shmem|Private_Dirty|Shared_Clean|Swap):/{printf "%-14s %8.1f\n", $1, $2/1024}' "/proc/$P/smaps_rollup"
echo
echo "== wątki: $(ls /proc/$P/task | wc -l)"
for t in /proc/$P/task/*; do cat "$t/comm"; done | sed 's/[0-9]*$//' | sort | uniq -c | sort -rn | head -15
echo
echo "== pamięć wg obszaru (RSS MiB)"
awk '
/^[0-9a-f]+-[0-9a-f]+ /{name=$6; if(name=="") name="[anon]"; if(name ~ /^\/memfd:/) name="[memfd]";
  if(name ~ /\/dev\/dri|nvidia/) name="[gpu] " name; next}
/^Rss:/{rss[name]+=$2}
END{for(n in rss) if(rss[n]>=2048) printf "%8.1f  %s\n", rss[n]/1024, n}' "/proc/$P/smaps" | sort -rn | head -25
echo
n=0
# glibc kładzie stertę każdej dodatkowej areny pod adresem wyrównanym do 64 MiB
while read -r range perms _ _ inode name; do
    [[ -z "${name:-}" && "$inode" == 0 && "$perms" == rw* ]] || continue
    a=${range%-*}
    (( (16#$a % 67108864) == 0 )) && n=$((n + 1))
done < "/proc/$P/maps"
echo "== areny malloc (sterty wątków): $n"
echo
echo "== miniatury na dysku"
du -sh "${XDG_CACHE_HOME:-$HOME/.cache}/whatevr-kde/thumbs" 2>/dev/null
} | tee "$out"
echo
echo "zapisano: $out"
