#!/bin/bash
set -eu
cd "$(dirname "$0")"
exec /bin/bash "Build Winter Planner.command" probe
