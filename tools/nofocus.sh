#!/bin/bash
# Sourced by the test/screenshot scripts: test windows must never take keyboard focus
# from whatever the user is doing on the other monitor.
printf '[display]\n\nwindow/size/no_focus=true\n' > override.cfg
trap 'rm -f override.cfg' EXIT
