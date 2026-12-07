#!/bin/sh
# KrKr2 Next (KiriKiri2) SDL3 host for RK3562 handhelds.
# usage: run.sh <game.xp3|game-dir> [extra args]
DIR=$(cd -- "$(dirname -- "$0")" && pwd)
ROM="${1:-}"
[ -n "$ROM" ] || { echo "usage: $0 <game.xp3|game-dir>"; exit 2; }
[ $# -gt 0 ] && shift
export LD_LIBRARY_PATH="$DIR/lib:${LD_LIBRARY_PATH:-}"
export LD_PRELOAD="$DIR/lib/libkrkr2-opengles.so${LD_PRELOAD:+:$LD_PRELOAD}"
export SDL_VIDEODRIVER="${SDL_VIDEODRIVER:-kmsdrm}"
export SDL_GAMECONTROLLERCONFIG="1900a4dd726b333536322d6a6f797300,rk3562-joystick,a:b1,b:b0,x:b2,y:b3,back:b8,start:b9,guide:b10,misc1:b17,leftstick:b11,rightstick:b12,dpup:b13,dpdown:b14,dpleft:b15,dpright:b16,leftshoulder:b4,rightshoulder:b5,lefttrigger:a2,righttrigger:a5,leftx:a0,lefty:a1,rightx:a3,righty:a4,platform:Linux,"
export SDL_VIDEO_EGL_DRIVER=libEGL.so
export SDL_AUDIODRIVER="${SDL_AUDIODRIVER:-alsa}"
export AUDIODEV=default
[ -f /home/ark/.config/.cn ] && export LANG=zh_CN.UTF-8 LC_ALL=zh_CN.UTF-8
HELPER="$DIR/lib/krkr2-exit-helper"
"$DIR/krkr2" --game "$ROM" "$@" &
KRKR_PID=$!
HELPER_PID=""
if [ -x "$HELPER" ]; then
    ( sleep 1; exec "$HELPER" "$KRKR_PID" ) &
    HELPER_PID=$!
fi
wait "$KRKR_PID"
RC=$?
[ -n "$HELPER_PID" ] && kill "$HELPER_PID" 2>/dev/null
exit $RC
