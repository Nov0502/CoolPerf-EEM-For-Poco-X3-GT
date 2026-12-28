#!/system/bin/sh
ui_print "********************************************"
ui_print "  NovNq CoolPerf + EEM v1.3.0 (Chopin)"
ui_print "  Profiles + ThermalMod + EEM + WebUI"
ui_print "********************************************"

OLD_MOD="/data/adb/modules/coolperf_eem_chopin"
[ -d "$OLD_MOD/system.off" ] && [ -d "$MODPATH/system" ] && mv -f "$MODPATH/system" "$MODPATH/system.off"

PERSIST_DIR="/data/adb/coolperf_eem"
mkdir -p "$PERSIST_DIR"

if [ ! -f "$PERSIST_DIR/config.env" ]; then
  cp -f "$MODPATH/config.default.env" "$PERSIST_DIR/config.env"
  ui_print "- Created default config at $PERSIST_DIR/config.env"
else
  # Merge any new keys from v1.1.0 without overwriting user settings
  while IFS= read -r line; do
    key="${line%%=*}"
    [ -z "$key" ] && continue
    grep -q "^${key}=" "$PERSIST_DIR/config.env" || echo "$line" >> "$PERSIST_DIR/config.env"
  done < "$MODPATH/config.default.env"
  ui_print "- Preserved & upgraded config at $PERSIST_DIR/config.env"
fi

if [ ! -f "$PERSIST_DIR/apps.conf" ]; then
  cat > "$PERSIST_DIR/apps.conf" <<'EOF'
com.mobile.legends=cool120
com.tencent.ig=cool60
com.pubg.krmobile=cool60
com.rekoo.pubgm=cool60
com.vng.pubgmobile=cool60
EOF
  ui_print "- Seeded default game rules (editable in WebUI)"
fi

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/coolperf.sh" 0 0 0755

ui_print "- Done! Open ReSukiSU Manager -> Modules -> WebUI."
