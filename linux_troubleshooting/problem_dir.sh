#!/usr/bin/bash

trb_path=./troubleshooting/current/

mkdir -p "$trb_path"

touch "$trb_path"/{COMPLAIN.md,RESOLVE.md,script.sh}

chmod u+x "$trb_path"/script.sh

echo "New troubleshooting directory has been created"
