#!/bin/zsh
# Prints Backtick's latency logs from the last N minutes (default 10) with the median per metric.
MIN="${1:-10}"
/usr/bin/log show --last "${MIN}m" --style compact --predicate 'subsystem == "dev.hunter.backtick" AND category == "latency"' \
  | grep -oE '(capture_ms|paste_ms|snapshot_ms)=[0-9.]+' \
  | awk -F= '{ v[$1] = v[$1] " " $2 }
      END { for (k in v) { n = split(v[k], a, " "); asort_n(a, n);
            printf "%s: n=%d median=%.1f ms max=%.1f ms\n", k, n, a[int((n+1)/2)], a[n] } }
      function asort_n(a, n,   i, j, t) { for (i = 2; i <= n; i++) { t = a[i]; j = i - 1;
            while (j > 0 && a[j] + 0 > t + 0) { a[j+1] = a[j]; j-- } a[j+1] = t } }'
