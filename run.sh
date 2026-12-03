#!/bin/sh
# Runs the clash server in the foreground with the settings from .env.
set -eu
cd "$(dirname "$0")"
set -a
. ./.env
set +a
exec liquidsoap clash.liq
