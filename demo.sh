#!/bin/bash
# The hands-on one step at a time, for the presenter or a participant: shows each command of
# handson.txt (the slides' commands), waits for Enter, runs it. Comments are shown as they are.
# At the prompt: Enter runs the command, s skips it, q quits. Ctrl-C stops a running command (a
# watch with -w, a wait) and the demo goes on with the next one.
#
#   ./demo.sh          every chapter
#   ./demo.sh 4        chapter 4 only (0 is the setup)
#
# With KUBECONFIG set (export KUBECONFIG=~/kcd/sso-config) and the files in ~/kcd (the setup of
# handson.txt: git clone of the hands-on's repo).
txt=${HANDSON:-$(cd "$(dirname "$0")" && pwd)/handson.txt}
chapter=${1:-}
[ -f "$txt" ] || { echo "no $txt"; exit 1; }
cd ~/kcd 2>/dev/null || true
trap 'echo' INT
# Variables a command sets (KEY, PORT) reach the loops below, which run in a child shell
set -a
show=0
while IFS= read -r line <&3; do
  case "$line" in
    '## '*)
      n=${line#\#\# }; n=${n%%.*}
      if [ -z "$chapter" ] || [ "$n" = "$chapter" ]; then
        show=1; printf '\n\033[1;34m== %s\033[0m\n' "${line#\#\# }"
      else
        show=0
      fi
      continue ;;
  esac
  [ "$show" = 1 ] || continue
  case "$line" in
    '') continue ;;
    '#'*) printf '\033[32m%s\033[0m\n' "$line"; continue ;;
  esac
  printf '\033[1;33m$ %s\033[0m ' "$line"
  if [ -n "${DEMO_AUTO:-}" ]; then
    echo
  else
    read -r answer </dev/tty
    case "$answer" in q) [ -z "$(jobs -p)" ] || kill $(jobs -p) 2>/dev/null; exit 0 ;; s) continue ;; esac
  fi
  case "$line" in
    *' -w'|*' -w '*) [ -n "${DEMO_AUTO:-}" ] && line="timeout ${DEMO_AUTO} $line" ;;
    # A loop in its own shell, so that Ctrl-C ends it (and 5 minutes at most)
    'until '*|'while '*) line="timeout --foreground 300 bash -c $(printf %q "$line")" ;;
  esac
  eval "$line"
done 3< "$txt"
[ -z "$(jobs -p)" ] || kill $(jobs -p) 2>/dev/null
exit 0
