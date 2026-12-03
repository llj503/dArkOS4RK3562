#!/bin/bash
EMU="$1"
ROM="$2"
case "$EMU" in
  krkr2-sdl3) exec /opt/krkr2-sdl3/run.sh "$ROM" ;;
  krkr2-next) exec /opt/krkr2-next/start_krkr.sh "$ROM" ;;
  *) exec /opt/krkr2-sdl3/run.sh "$ROM" ;;
esac
