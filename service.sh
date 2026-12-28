#!/system/bin/sh
MODDIR="${0%/*}"

until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done

sleep 3
sh "$MODDIR/coolperf.sh" apply

# Start background Thermal Guard daemon (10s poll, zero busy-wait)
sh "$MODDIR/coolperf.sh" guard_loop >/dev/null 2>&1 &

# Delayed EEM undervolt on boot (60s safety window)
(
    sleep 60
    . /data/adb/coolperf_eem/config.env 2>/dev/null
    [ "$EEM_BOOT" = "1" ] && sh "$MODDIR/coolperf.sh" apply_eem
) &
