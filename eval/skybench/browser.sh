#!/bin/bash
# The settings of their cloud/browser.sh, with the Chromium of this machine.
export GNOME_ACCESSIBILITY=1 ACCESSIBILITY_ENABLED=1
exec "$CHROME" --force-renderer-accessibility --no-sandbox --test-type --no-first-run --no-default-browser-check --disable-sync \
  --disable-background-networking --disable-component-update --password-store=basic --disable-dev-shm-usage \
  --user-data-dir="$BENCH_OUT/profile" --lang=en-US --start-maximized "$1" > "$BENCH_OUT/chromium.log" 2>&1
