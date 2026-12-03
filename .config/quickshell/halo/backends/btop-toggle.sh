#!/usr/bin/env bash
# Opens btop in a floating window; if it's already open, closes it
pkill -f -- '--class btop-float' || exec kitty --class btop-float -e btop
