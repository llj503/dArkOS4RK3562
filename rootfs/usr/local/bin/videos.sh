#!/bin/bash
# Movies dispatcher: kodi (default) or the original ffplay mediaplayer.
EMU="${1:-kodi}"
ROM="$2"
GOV="$3"

case "$EMU" in
  mediaplayer|ffplay|internal)
    sudo perfmax "$GOV" "$ROM"
    /usr/local/bin/mediaplayer.sh "$ROM"
    sudo perfnorm
    ;;
  kodi|*)
    /usr/local/bin/Kodi.sh "$ROM"
    ;;
esac
