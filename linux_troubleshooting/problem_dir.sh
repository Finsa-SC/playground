#!/usr/bin/bash

trb_path=./troubleshooting/current/
problem_file=/home/silence-suzuka/Downloads/PROBLEM.md
script_file=/home/silence-suzuka/Downloads/script.sh

if [[ -e "$trb_path" ]]; then
  echo "Directory 'current' is already exist! Make sure if you backup your data first."
  exit 0
fi
  
mkdir -p "$trb_path"

touch "$trb_path"/SOLVING.md

if [[ ! -f "$script_file" && ! -f "$problem_file" ]]; then
  echo "Script or Problem File does not exists on Downloads directory!"
  exit 0
fi

mv "$script_file" "$problem_file" "$trb_path"

chmod u+x "$trb_path"/script.sh

echo "New troubleshooting directory has been created"
