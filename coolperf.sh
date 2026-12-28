#!/system/bin/sh

MODDIR="${0%/*}"
PERSIST_DIR="/data/adb/coolperf_eem"
CFG="$PERSIST_DIR/config.env"
APPS_CFG="$PERSIST_DIR/apps.conf"
STATE_FILE="$PERSIST_DIR/guard_state"
ACTIVE_FILE="$PERSIST_DIR/active_state"
TARGET_GPU_FILE="$PERSIST_DIR/target_gpu"

read_val() {
    if [ -r "$1" ]; then
        IFS= read -r _rv < "$1" 2>/dev/null && printf '%s' "$_rv" || printf '%s' "${2:-0}"
    else
        printf '%s' "${2:-0}"
    fi
}

read_eem_opp0() {
    _f="$1"
    [ -r "$_f" ] || { printf '0'; return; }
    while IFS= read -r _ln; do
        case "$_ln" in
            \[0\]*volt\ =\ \[*)
                _v="${_ln##*volt = \[}"
                printf '%s' "${_v%%\]*}"
                return
                ;;
        esac
    done < "$_f"
    printf '0'
}

mkdir -p "$PERSIST_DIR"
[ ! -f "$CFG" ] && [ -f "$MODDIR/config.default.env" ] && cp -f "$MODDIR/config.default.env" "$CFG"
[ ! -f "$APPS_CFG" ] && touch "$APPS_CFG"
. "$CFG"

# Defaults for upgraded configs
DEFAULT_PROFILE="${DEFAULT_PROFILE:-daily}"
APP_WATCH="${APP_WATCH:-1}"
THERMALMOD_LIVE="${THERMALMOD_LIVE:-0}"
CUST_A55="${CUST_A55:-2000000}"
CUST_A78M="${CUST_A78M:-2200000}"
CUST_A78B="${CUST_A78B:-2127000}"
CUST_GPU="${CUST_GPU:-715000}"
CUST_HZ="${CUST_HZ:-120}"

save_cfg() {
    cat > "$CFG" <<EOF
PROFILE="$PROFILE"
DEFAULT_PROFILE="$DEFAULT_PROFILE"
APP_WATCH="$APP_WATCH"
THERMALMOD_LIVE="$THERMALMOD_LIVE"
AUTO_GUARD="$AUTO_GUARD"
THERMAL_CEILING="$THERMAL_CEILING"
MIUI_BYPASS="$MIUI_BYPASS"
TOUCH_240="$TOUCH_240"
CUST_A55="$CUST_A55"
CUST_A78M="$CUST_A78M"
CUST_A78B="$CUST_A78B"
CUST_GPU="$CUST_GPU"
CUST_HZ="$CUST_HZ"
EEM_BOOT="$EEM_BOOT"
EEM_L="$EEM_L"
EEM_BL="$EEM_BL"
EEM_B="$EEM_B"
EEM_CCI="$EEM_CCI"
EEM_GPU="$EEM_GPU"
EEM_GPU_HI="$EEM_GPU_HI"
EOF
}

clamp() {
    val="$1"; min="$2"; max="$3"
    [ "$val" -lt "$min" ] 2>/dev/null && val="$min"
    [ "$val" -gt "$max" ] 2>/dev/null && val="$max"
    echo "$val"
}

normalize_profile() {
    case "$1" in
        mlbb) echo "cool120" ;;
        pubgm) echo "cool60" ;;
        daily|cool60|cool90|cool120|max|custom) echo "$1" ;;
        *) echo "daily" ;;
    esac
}

restore_kernel_thermals() {
    if [ "$THERMALMOD_LIVE" = "1" ]; then
        if [ -f /proc/ppm/policy_status ]; then
            for pol in PPM_POLICY_THERMAL PPM_POLICY_PWR_THRO; do
                idx=$(grep "$pol" /proc/ppm/policy_status 2>/dev/null | sed -n 's/.*\[\([0-9]*\)\].*/\1/p')
                [ -n "$idx" ] && echo "$idx 0" > /proc/ppm/policy_status 2>/dev/null
            done
        fi
        for tz in /sys/class/thermal/thermal_zone*; do
            [ -f "$tz/mode" ] && echo "disabled" > "$tz/mode" 2>/dev/null
        done
        [ -f /proc/gpufreq/gpufreq_limit_table ] && echo "3 0 0" > /proc/gpufreq/gpufreq_limit_table 2>/dev/null
        [ -f /sys/class/thermal/thermal_message/sconfig ] && echo 10 > /sys/class/thermal/thermal_message/sconfig 2>/dev/null
        return
    fi

    if [ -f /proc/ppm/policy_status ]; then
        for pol in PPM_POLICY_THERMAL PPM_POLICY_PWR_THRO PPM_POLICY_HARD_USER_LIMIT; do
            idx=$(grep "$pol" /proc/ppm/policy_status 2>/dev/null | sed -n 's/.*\[\([0-9]*\)\].*/\1/p')
            [ -n "$idx" ] && echo "$idx 1" > /proc/ppm/policy_status 2>/dev/null
        done
    fi

    for tz in /sys/class/thermal/thermal_zone*; do
        if [ -f "$tz/mode" ]; then
            cur=$(cat "$tz/mode" 2>/dev/null)
            [ "$cur" = "disabled" ] && echo "enabled" > "$tz/mode" 2>/dev/null
        fi
    done

    [ -f /proc/gpufreq/gpufreq_limit_table ] && echo "3 1 1" > /proc/gpufreq/gpufreq_limit_table 2>/dev/null

    if [ -f /sys/class/thermal/thermal_message/sconfig ]; then
        if [ "$MIUI_BYPASS" = "1" ]; then
            echo 10 > /sys/class/thermal/thermal_message/sconfig 2>/dev/null
        else
            echo 0 > /sys/class/thermal/thermal_message/sconfig 2>/dev/null
        fi
    fi
}

gpu_khz_to_idx() {
    case "$1" in
        836000) echo 0 ;;
        765000) echo 7 ;;
        715000) echo 12 ;;
        675000) echo 16 ;;
        654000) echo 17 ;;
        634000) echo 18 ;;
        593000) echo 20 ;;
        553000) echo 22 ;;
        512000) echo 24 ;;
        492000) echo 25 ;;
        *) echo 12 ;;
    esac
}

lock_gpu_cap() {
    _gkhz="$1"
    _gidx=$(gpu_khz_to_idx "$_gkhz")
    [ -f /proc/gpufreq/gpufreq_opp_freq ] && echo 0 > /proc/gpufreq/gpufreq_opp_freq 2>/dev/null
    [ -f /sys/module/ged/parameters/gpu_cust_boost_freq ] && echo 350000 > /sys/module/ged/parameters/gpu_cust_boost_freq 2>/dev/null
    if [ -f /sys/module/ged/parameters/gpu_cust_upbound_freq ]; then
        chmod 0644 /sys/module/ged/parameters/gpu_cust_upbound_freq 2>/dev/null
        echo "$_gkhz" > /sys/module/ged/parameters/gpu_cust_upbound_freq 2>/dev/null
        chmod 0444 /sys/module/ged/parameters/gpu_cust_upbound_freq 2>/dev/null
    fi
    for _ghal in /sys/kernel/ged/hal/custom_upbound_gpu_freq /d/ged/hal/custom_upbound_gpu_freq /sys/kernel/debug/ged/hal/custom_upbound_gpu_freq; do
        [ -f "$_ghal" ] && echo "$_gidx" > "$_ghal" 2>/dev/null
    done
    [ -f /sys/module/ged/parameters/gpu_dvfs_enable ] && echo 1 > /sys/module/ged/parameters/gpu_dvfs_enable 2>/dev/null
}

apply_caps() {
    a55_max="$1"
    a78m_max="$2"
    a78b_max="$3"
    gpu_max="$4"

    chmod 0644 /sys/devices/system/cpu/cpufreq/policy*/scaling_*_freq 2>/dev/null

    echo 500000 > /sys/devices/system/cpu/cpufreq/policy0/scaling_min_freq 2>/dev/null
    echo 437000 > /sys/devices/system/cpu/cpufreq/policy4/scaling_min_freq 2>/dev/null
    echo 659000 > /sys/devices/system/cpu/cpufreq/policy7/scaling_min_freq 2>/dev/null

    echo "$a55_max" > /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq 2>/dev/null
    echo "$a78m_max" > /sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq 2>/dev/null
    echo "$a78b_max" > /sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq 2>/dev/null

    # Lock max freqs so MIUI PowerHAL / Joyose cannot reset caps while keeping min_freq free
    chmod 0444 /sys/devices/system/cpu/cpufreq/policy*/scaling_max_freq 2>/dev/null

    if [ -f /proc/ppm/policy/hard_userlimit_min_cpu_freq ]; then
        echo "0 500000" > /proc/ppm/policy/hard_userlimit_min_cpu_freq 2>/dev/null
        echo "1 437000" > /proc/ppm/policy/hard_userlimit_min_cpu_freq 2>/dev/null
        echo "2 659000" > /proc/ppm/policy/hard_userlimit_min_cpu_freq 2>/dev/null
    fi
    if [ -f /proc/ppm/policy/hard_userlimit_max_cpu_freq ]; then
        echo "0 $a55_max" > /proc/ppm/policy/hard_userlimit_max_cpu_freq 2>/dev/null
        echo "1 $a78m_max" > /proc/ppm/policy/hard_userlimit_max_cpu_freq 2>/dev/null
        echo "2 $a78b_max" > /proc/ppm/policy/hard_userlimit_max_cpu_freq 2>/dev/null
    fi

    echo "$gpu_max" > "$TARGET_GPU_FILE"
    lock_gpu_cap "$gpu_max"
}

apply_touch() {
    for thp in /sys/class/touch/touch_dev /sys/devices/virtual/touch/touch_dev; do
        if [ -d "$thp" ]; then
            if [ "$TOUCH_240" = "1" ]; then
                echo 0 > "$thp/touch_thp_smooth" 2>/dev/null
                echo 0 > "$thp/touch_thp_noisefilter" 2>/dev/null
                echo 1 > "$thp/touch_thp_movethd" 2>/dev/null
                echo 1 > "$thp/touch_thp_downthd" 2>/dev/null
                echo 1 > "$thp/touch_thp_upthd" 2>/dev/null
            else
                echo 1 > "$thp/touch_thp_smooth" 2>/dev/null
                echo 1 > "$thp/touch_thp_noisefilter" 2>/dev/null
            fi
        fi
    done
}

apply_profile() {
    step_level="${1:-0}"  # 0=normal, 1=warm stepdown, 2=emergency failsafe
    prof_override="$(normalize_profile "${2:-$PROFILE}")"
    restore_kernel_thermals
    apply_touch

    [ -f /sys/kernel/fpsgo/common/fpsgo_enable ] && echo 1 > /sys/kernel/fpsgo/common/fpsgo_enable 2>/dev/null
    for lat in /sys/devices/system/cpu/cpu*/power/pm_qos_resume_latency_us; do
        [ -f "$lat" ] && echo 100 > "$lat" 2>/dev/null
    done

    hz_mode="adaptive"
    case "$prof_override" in
        cool120)
            a55=2000000; a78m=2200000; a78b=2127000; gpu=715000
            pwr_mode=0; cci_mode=1; s_boost=0; st_boost=0; dfps=120; g_mode=1; hz_mode="120"
            ;;
        cool90)
            a55=2000000; a78m=2200000; a78b=2127000; gpu=715000
            pwr_mode=0; cci_mode=1; s_boost=0; st_boost=0; dfps=90; g_mode=1; hz_mode="120"
            ;;
        cool60)
            a55=1800000; a78m=1985000; a78b=1938000; gpu=654000
            pwr_mode=0; cci_mode=0; s_boost=0; st_boost=0; dfps=60; g_mode=1; hz_mode="60"
            ;;
        max)
            a55=2000000; a78m=2600000; a78b=2600000; gpu=836000
            pwr_mode=3; cci_mode=1; s_boost=0; st_boost=5; dfps=120; g_mode=1; hz_mode="120"
            ;;
        custom)
            a55="$CUST_A55"; a78m="$CUST_A78M"; a78b="$CUST_A78B"; gpu="$CUST_GPU"
            pwr_mode=0; cci_mode=1; s_boost=0; st_boost=0; dfps="$CUST_HZ"; g_mode=1; hz_mode="$CUST_HZ"
            ;;
        daily|*)
            a55=2000000; a78m=2354000; a78b=2292000; gpu=715000
            pwr_mode=0; cci_mode=0; s_boost=0; st_boost=0; dfps=0; g_mode=0; hz_mode="adaptive"
            ;;
    esac

    if [ "$THERMALMOD_LIVE" = "1" ]; then
        a55=2000000; a78m=2600000; a78b=2600000; gpu=836000
        pwr_mode=3; cci_mode=1; s_boost=1; st_boost=15
    elif [ "$step_level" = "1" ]; then
        # Smooth stepdown: GPU at 675 MHz (550mV floor) + A78 ~2.0GHz keeps 120fps steady without harsh drops
        a55=2000000; a78m=1985000; a78b=1938000; gpu=675000
        pwr_mode=0; cci_mode=1; s_boost=0; st_boost=0
    elif [ "$step_level" = "2" ]; then
        a55=1625000; a78m=1624000; a78b=1632000; gpu=553000
        pwr_mode=0; cci_mode=0; s_boost=0; st_boost=0
    fi

    echo "$pwr_mode" > /proc/cpufreq/cpufreq_power_mode 2>/dev/null
    echo "$cci_mode" > /proc/cpufreq/cpufreq_cci_mode 2>/dev/null
    echo "$s_boost" > /proc/sys/kernel/sched_boost 2>/dev/null
    echo "$s_boost" > /sys/devices/system/cpu/sched/sched_boost 2>/dev/null
    echo "$st_boost" > /dev/stune/schedtune.boost 2>/dev/null
    echo "$st_boost" > /dev/stune/foreground/schedtune.boost 2>/dev/null

    [ -f /sys/module/ged/parameters/gx_dfps ] && echo "$dfps" > /sys/module/ged/parameters/gx_dfps 2>/dev/null
    [ -f /sys/module/ged/parameters/gx_game_mode ] && echo "$g_mode" > /sys/module/ged/parameters/gx_game_mode 2>/dev/null
    [ -f /sys/module/ged/parameters/gx_force_cpu_boost ] && echo 0 > /sys/module/ged/parameters/gx_force_cpu_boost 2>/dev/null

    if [ "$step_level" = "0" ]; then
        if [ "$hz_mode" = "60" ]; then
            settings put system min_refresh_rate 60.0 2>/dev/null
            settings put system peak_refresh_rate 60.0 2>/dev/null
            settings put system user_refresh_rate 60 2>/dev/null
        elif [ "$hz_mode" = "120" ]; then
            settings put system min_refresh_rate 120.0 2>/dev/null
            settings put system peak_refresh_rate 120.0 2>/dev/null
            settings put system user_refresh_rate 120 2>/dev/null
        else
            settings put system min_refresh_rate 60.0 2>/dev/null
            settings put system peak_refresh_rate 120.0 2>/dev/null
            settings put system user_refresh_rate 120 2>/dev/null
        fi
    fi

    echo "$prof_override" > "$ACTIVE_FILE"
    apply_caps "$a55" "$a78m" "$a78b" "$gpu"
}

apply_eem() {
    EEM_L=$(clamp "$EEM_L" -18 0)
    EEM_BL=$(clamp "$EEM_BL" -18 0)
    EEM_B=$(clamp "$EEM_B" -18 0)
    EEM_CCI=$(clamp "$EEM_CCI" -18 0)
    EEM_GPU=$(clamp "$EEM_GPU" -18 0)
    EEM_GPU_HI=$(clamp "$EEM_GPU_HI" -10 0)

    write_eem() {
        p="$1"; v="$2"
        if [ -f "$p" ]; then
            chmod 664 "$p" 2>/dev/null
            echo "$v" > "$p" 2>/dev/null
        fi
    }

    write_eem /proc/eem/EEM_DET_L/eem_offset "$EEM_L"
    write_eem /proc/eem/EEM_DET_BL/eem_offset "$EEM_BL"
    write_eem /proc/eem/EEM_DET_B/eem_offset "$EEM_B"
    write_eem /proc/eem/EEM_DET_CCI/eem_offset "$EEM_CCI"
    write_eem /proc/eemg/EEMG_DET_GPU/eemg_offset "$EEM_GPU"
    write_eem /proc/eemg/EEMG_DET_GPU_HI/eemg_offset "$EEM_GPU_HI"
}

get_fg_pkg() {
    pkg=$(dumpsys window 2>/dev/null | grep -m1 -E "mCurrentFocus|mFocusedApp" | sed -n 's/.* \([a-zA-Z0-9_.]*\)\/.*/\1/p')
    echo "$pkg"
}

guard_loop() {
    cur_level=0
    cur_prof="$(normalize_profile "$PROFILE")"
    echo "normal" > "$STATE_FILE"
    tick=0
    target_prof="$cur_prof"

    while true; do
        # Fast screen-state check via backlight brightness (0 = screen off)
        bl=$(read_val /sys/class/leds/lcd-backlight/brightness 1)
        if [ "${bl:-1}" -eq 0 ] 2>/dev/null; then
            sleep 15
            continue
        fi
        sleep 1

        tick=$((tick + 1))

        # Every 1s: zero-fork check that PowerHAL/FPSGO did not override GPU cap back to 836MHz
        tgpu=$(read_val "$TARGET_GPU_FILE" 0)
        cgpu=$(read_val /sys/module/ged/parameters/gpu_cust_upbound_freq 0)
        if [ "$tgpu" -gt 0 ] 2>/dev/null && [ "$cgpu" != "$tgpu" ]; then
            lock_gpu_cap "$tgpu"
        fi

        # Every 5s: reload config, check foreground app & thermal ceiling
        [ $((tick % 5)) -ne 0 ] && continue

        . "$CFG"
        DEFAULT_PROFILE="$(normalize_profile "${DEFAULT_PROFILE:-daily}")"
        PROFILE="$(normalize_profile "${PROFILE:-daily}")"

        target_prof="$PROFILE"
        if [ "$APP_WATCH" = "1" ]; then
            fg=$(get_fg_pkg)
            if [ -n "$fg" ]; then
                rule=$(grep "^${fg}=" "$APPS_CFG" 2>/dev/null | head -n1 | cut -d'=' -f2)
                if [ -n "$rule" ]; then
                    target_prof="$(normalize_profile "$rule")"
                else
                    target_prof="$DEFAULT_PROFILE"
                fi
            fi
        fi

        next_level="$cur_level"
        if [ "$THERMALMOD_LIVE" = "1" ]; then
            next_level=0
        else
            btemp=$(read_val /sys/class/power_supply/battery/temp 0)
            if [ "$btemp" -gt 0 ] 2>/dev/null; then
                ceil="${THERMAL_CEILING:-440}"
                hyst=$((ceil - 20))
                if [ "$btemp" -ge 475 ]; then
                    next_level=2
                elif [ "$AUTO_GUARD" = "1" ] && [ "$btemp" -ge "$ceil" ]; then
                    [ "$cur_level" -lt 1 ] && next_level=1
                    [ "$btemp" -lt 475 ] && [ "$cur_level" -eq 2 ] && next_level=1
                elif [ "$btemp" -le "$hyst" ]; then
                    next_level=0
                fi
            fi
        fi

        if [ "$next_level" != "$cur_level" ] || [ "$target_prof" != "$cur_prof" ]; then
            cur_level="$next_level"
            cur_prof="$target_prof"
            if [ "$THERMALMOD_LIVE" = "1" ]; then
                echo "thermod_live" > "$STATE_FILE"
            else
                case "$cur_level" in
                    0) echo "normal" > "$STATE_FILE" ;;
                    1) echo "guard_stepdown" > "$STATE_FILE" ;;
                    2) echo "failsafe_48c" > "$STATE_FILE" ;;
                esac
            fi
            apply_profile "$cur_level" "$cur_prof"
        fi
    done
}

print_apps_json() {
    printf "["
    first=1
    while IFS='=' read -r pkg prof; do
        [ -z "$pkg" ] && continue
        [ "$first" -eq 0 ] && printf ","
        first=0
        printf '{"pkg":"%s","prof":"%s"}' "$pkg" "$prof"
    done < "$APPS_CFG"
    printf "]"
}

print_status() {
    btemp=$(read_val /sys/class/power_supply/battery/temp 0)
    ctemp=$(read_val /sys/class/thermal/thermal_zone4/temp 0)
    ptemp=$(read_val /sys/class/thermal/thermal_zone6/temp 0)
    curr=$(read_val /sys/class/power_supply/battery/current_now 0)
    volt=$(read_val /sys/class/power_supply/battery/voltage_now 0)
    p0_max=$(read_val /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq 0)
    p4_max=$(read_val /sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq 0)
    p7_max=$(read_val /sys/devices/system/cpu/cpufreq/policy7/scaling_max_freq 0)
    p0_cur=$(read_val /sys/devices/system/cpu/cpufreq/policy0/scaling_cur_freq 0)
    p4_cur=$(read_val /sys/devices/system/cpu/cpufreq/policy4/scaling_cur_freq 0)
    p7_cur=$(read_val /sys/devices/system/cpu/cpufreq/policy7/scaling_cur_freq 0)
    gpu_max=$(read_val /sys/module/ged/parameters/gpu_cust_upbound_freq 0)
    g_raw=$(read_val /sys/module/ged/parameters/gpu_loading 0)
    gpu_load="${g_raw%% *}"

    ppm_th=0
    if [ -r /proc/ppm/policy_status ]; then
        while IFS= read -r _pln; do
            case "$_pln" in
                *PPM_POLICY_THERMAL*enabled*) ppm_th=1; break ;;
            esac
        done < /proc/ppm/policy_status
    fi

    tz_on=0
    for _tzm in /sys/class/thermal/thermal_zone*/mode; do
        [ "$(read_val "$_tzm" "")" = "enabled" ] && tz_on=$((tz_on + 1))
    done

    gstate=$(read_val "$STATE_FILE" "normal")
    [ "$THERMALMOD_LIVE" = "1" ] && gstate="thermod_live"
    overlay_on=0
    [ -d "$MODDIR/system/vendor/etc" ] && overlay_on=1
    active_prof=$(read_val "$ACTIVE_FILE" "$PROFILE")

    eb_v=$(read_eem_opp0 /proc/eem/EEM_DET_B/eem_cur_volt)
    ebl_v=$(read_eem_opp0 /proc/eem/EEM_DET_BL/eem_cur_volt)
    el_v=$(read_eem_opp0 /proc/eem/EEM_DET_L/eem_cur_volt)
    eg_v=$(read_eem_opp0 /proc/eemg/EEMG_DET_GPU/eemg_cur_volt)

    eb_o=$(read_val /proc/eem/EEM_DET_B/eem_offset 0)
    ebl_o=$(read_val /proc/eem/EEM_DET_BL/eem_offset 0)
    el_o=$(read_val /proc/eem/EEM_DET_L/eem_offset 0)
    ecci_o=$(read_val /proc/eem/EEM_DET_CCI/eem_offset 0)
    eg_o=$(read_val /proc/eemg/EEMG_DET_GPU/eemg_offset 0)
    eghi_o=$(read_val /proc/eemg/EEMG_DET_GPU_HI/eemg_offset 0)

    apps_json=$(print_apps_json)

    printf '{"profile":"%s","default_profile":"%s","app_watch":"%s","thermod_live":"%s","thermod_overlay":%d,"auto_guard":"%s","ceiling":%s,"miui_bypass":"%s","touch_240":"%s","custom":{"a55":%s,"a78m":%s,"a78b":%s,"gpu":%s,"hz":%s},"eem_boot":"%s","guard_state":"%s","ppm_thermal":%d,"tz_on":%d,"batt_temp":%s,"cpu_temp":%s,"pmic_temp":%s,"batt_curr":%s,"batt_volt":%s,"p0_cur":%s,"p4_cur":%s,"p7_cur":%s,"p0_max":%s,"p4_max":%s,"p7_max":%s,"gpu_max":%s,"gpu_load":%s,"eem_live":{"l":%s,"bl":%s,"b":%s,"cci":%s,"gpu":%s,"gpu_hi":%s},"eem_saved":{"l":%s,"bl":%s,"b":%s,"cci":%s,"gpu":%s,"gpu_hi":%s},"volt_opp0":{"l":%s,"bl":%s,"b":%s,"gpu":%s},"apps":%s}\n' \
        "$active_prof" "$DEFAULT_PROFILE" "$APP_WATCH" "$THERMALMOD_LIVE" "$overlay_on" \
        "$AUTO_GUARD" "$THERMAL_CEILING" "$MIUI_BYPASS" "$TOUCH_240" \
        "$CUST_A55" "$CUST_A78M" "$CUST_A78B" "$CUST_GPU" "$CUST_HZ" \
        "$EEM_BOOT" "$gstate" "$ppm_th" "$tz_on" \
        "$btemp" "$ctemp" "$ptemp" "$curr" "$volt" \
        "$p0_cur" "$p4_cur" "$p7_cur" "$p0_max" "$p4_max" "$p7_max" \
        "$gpu_max" "${gpu_load:-0}" \
        "$el_o" "$ebl_o" "$eb_o" "$ecci_o" "$eg_o" "$eghi_o" \
        "$EEM_L" "$EEM_BL" "$EEM_B" "$EEM_CCI" "$EEM_GPU" "$EEM_GPU_HI" \
        "$el_v" "$ebl_v" "$eb_v" "$eg_v" "$apps_json"
}

case "$1" in
    apply)
        echo "normal" > "$STATE_FILE"
        apply_profile 0 "$PROFILE"
        ;;
    set_profile)
        PROFILE="$(normalize_profile "${2:-daily}")"
        [ "$APP_WATCH" = "0" ] || DEFAULT_PROFILE="$PROFILE"
        save_cfg
        echo "normal" > "$STATE_FILE"
        apply_profile 0 "$PROFILE"
        ;;
    set_custom)
        CUST_A55="${2:-2000000}"
        CUST_A78M="${3:-2200000}"
        CUST_A78B="${4:-2127000}"
        CUST_GPU="${5:-715000}"
        CUST_HZ="${6:-120}"
        PROFILE="custom"
        save_cfg
        apply_profile 0 "custom"
        ;;
    set_guard)
        AUTO_GUARD="${2:-1}"
        THERMAL_CEILING=$(clamp "${3:-440}" 390 470)
        MIUI_BYPASS="${4:-1}"
        TOUCH_240="${5:-1}"
        save_cfg
        apply_profile 0
        ;;
    set_thermod_live)
        THERMALMOD_LIVE="${2:-0}"
        save_cfg
        if [ "$THERMALMOD_LIVE" = "1" ]; then
            echo "thermod_live" > "$STATE_FILE"
        else
            echo "normal" > "$STATE_FILE"
        fi
        apply_profile 0
        ;;
    set_thermod_overlay)
        en="${2:-1}"
        if [ "$en" = "1" ] && [ -d "$MODDIR/system.off" ] && [ ! -d "$MODDIR/system" ]; then
            mv -f "$MODDIR/system.off" "$MODDIR/system"
        elif [ "$en" = "0" ] && [ -d "$MODDIR/system" ]; then
            mv -f "$MODDIR/system" "$MODDIR/system.off"
        fi
        ;;
    reboot_now)
        svc power reboot || reboot
        ;;
    set_app_watch)
        APP_WATCH="${2:-1}"
        DEFAULT_PROFILE="$(normalize_profile "${3:-daily}")"
        save_cfg
        ;;
    set_app)
        pkg="$2"; prof="$(normalize_profile "$3")"
        if [ -n "$pkg" ]; then
            grep -v "^${pkg}=" "$APPS_CFG" > "${APPS_CFG}.tmp" 2>/dev/null
            echo "${pkg}=${prof}" >> "${APPS_CFG}.tmp"
            mv -f "${APPS_CFG}.tmp" "$APPS_CFG"
        fi
        ;;
    del_app)
        pkg="$2"
        if [ -n "$pkg" ]; then
            grep -v "^${pkg}=" "$APPS_CFG" > "${APPS_CFG}.tmp" 2>/dev/null
            mv -f "${APPS_CFG}.tmp" "$APPS_CFG"
        fi
        ;;
    list_pkgs)
        pm list packages -3 2>/dev/null | sed 's/^package://' | sort
        ;;
    apply_eem)
        apply_eem
        ;;
    save_eem)
        EEM_L=$(clamp "${2:-0}" -18 0)
        EEM_BL=$(clamp "${3:-0}" -18 0)
        EEM_B=$(clamp "${4:-0}" -18 0)
        EEM_CCI=$(clamp "${5:-0}" -18 0)
        EEM_GPU=$(clamp "${6:-0}" -18 0)
        EEM_GPU_HI=$(clamp "${7:-0}" -10 0)
        EEM_BOOT="${8:-1}"
        save_cfg
        apply_eem
        ;;
    reset_eem)
        EEM_L=0; EEM_BL=0; EEM_B=0; EEM_CCI=0; EEM_GPU=0; EEM_GPU_HI=0
        save_cfg
        apply_eem
        ;;
    guard_loop)
        guard_loop
        ;;
    status)
        print_status
        ;;
esac
