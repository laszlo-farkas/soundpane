#!/bin/sh
set -eu

if [ "$#" -ne 8 ] || [ "$1" != "--parent-pid" ] || [ "$3" != "--target" ] \
  || [ "$5" != "--staged" ] || [ "$7" != "--cleanup" ]; then
  exit 2
fi

parent_pid=$2
target=$4
staged=$6
cleanup=$8
case "$parent_pid" in ''|*[!0-9]*) exit 2 ;; esac
case "$target" in /*/Soundpane.app) ;; *) exit 2 ;; esac
case "$staged" in "$target"/../.Soundpane.update-*.app) ;; *)
  [ "$(dirname "$staged")" = "$(dirname "$target")" ] || exit 2
  case "$(basename "$staged")" in .Soundpane.update-*.app) ;; *) exit 2 ;; esac
  ;;
esac
case "$(basename "$cleanup")" in SoundpaneUpdate-*) ;; *) exit 2 ;; esac
cleanup_parent=$(dirname "$cleanup")
temporary_directory=${TMPDIR%/}
[ "$cleanup_parent" = "$temporary_directory" ] || [ "$cleanup_parent" = /tmp ] || exit 2

parent_dir=$(dirname "$target")
backup="$parent_dir/.Soundpane.previous-$$.app"
while kill -0 "$parent_pid" 2>/dev/null; do sleep 0.1; done

if ! mv "$target" "$backup"; then exit 1; fi
if ! mv "$staged" "$target"; then
  mv "$backup" "$target" || true
  exit 1
fi

if ! /usr/bin/open -n "$target"; then
  mv "$target" "$staged" || true
  mv "$backup" "$target" || exit 1
  /usr/bin/open -n "$target" >/dev/null 2>&1 || true
  rm -rf "$staged"
  exit 1
fi

rm -rf "$backup" "$cleanup"
