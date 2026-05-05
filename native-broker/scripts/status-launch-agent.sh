#!/usr/bin/env bash
set -euo pipefail

LABEL="com.allennikka.mimestream-local-broker"
launchctl print "gui/$(id -u)/$LABEL"
