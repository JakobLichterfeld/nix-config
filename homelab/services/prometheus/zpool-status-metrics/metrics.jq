# Turns the output of `zpool status --json --json-int` into Prometheus text format.
#
# Vdevs are found by walking the whole pool object instead of following fixed keys,
# so data, log, cache, special and dedup vdevs are covered at any nesting depth.
# A value that is not a number aborts the run: a failing unit and a stale metrics
# file are alerted on, a silently wrong 0 would not be.

[
  (.pools // {}) | to_entries[] | .key as $pool
  | .value | .. | objects
  | select(has("name") and has("read_errors") and has("write_errors") and has("checksum_errors"))
  | . as $vdev
  | ("read", "write", "checksum") as $type
  | {
      pool: $pool,
      vdev: $vdev.name,
      type: $type,
      value: ($vdev["\($type)_errors"] | tonumber)
    }
] as $vdevErrors

# A pool without error_count aborts the run as well (tonumber fails on null):
# unknown must neither be reported as 0 nor leave the pool silently unmonitored.
| [
    (.pools // {}) | to_entries[]
    | { pool: .key, value: (.value.error_count | tonumber) }
  ] as $dataErrors

| "# HELP zpool_status_vdev_errors Error counter of a vdev as shown by zpool status.",
  "# TYPE zpool_status_vdev_errors gauge",
  (
    # a vdev name occurring twice in one pool would be a duplicate series, which makes
    # the textfile collector reject the whole file, so equal series are summed
    $vdevErrors | group_by([.pool, .vdev, .type])[]
    | "zpool_status_vdev_errors{pool=\(.[0].pool | @json),vdev=\(.[0].vdev | @json),type=\(.[0].type | @json)} \(map(.value) | add)"
  ),
  "# HELP zpool_status_pool_data_errors Number of data errors of a pool as shown by zpool status.",
  "# TYPE zpool_status_pool_data_errors gauge",
  (
    $dataErrors[]
    | "zpool_status_pool_data_errors{pool=\(.pool | @json)} \(.value)"
  )
