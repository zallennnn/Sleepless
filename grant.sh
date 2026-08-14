#!/usr/bin/env bash
# grant.sh — install ONLY the passwordless grant that lets Sleepless toggle lid-close
# sleep without a prompt. Run it explicitly from a source checkout you have reviewed;
# it is intentionally not shipped inside the writable application bundle.
#
# It writes one tightly scoped sudoers drop-in (root:wheel, 0440) permitting exactly three
# commands and nothing else. See SECURITY.md. Undo with uninstall.sh (or sudo rm the file).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUDOERS_DST="/etc/sudoers.d/sleepless-disablesleep"
# Resolve the real user. SLEEPLESS_USER supports deliberate scripted use; SUDO_USER supports
# invoking this script through sudo; the normal reviewed-source flow uses the current caller.
USER_NAME="${SLEEPLESS_USER:-${SUDO_USER:-$(id -un)}}"
# Never install a root-owned grant (it is useless and not what the user wants): if we somehow
# resolved to root/empty, fall back to the GUI console user, and refuse if still unresolved.
if [ -z "$USER_NAME" ] || [ "$USER_NAME" = "root" ]; then
  USER_NAME="$(stat -f%Su /dev/console 2>/dev/null || true)"
fi
if [ -z "$USER_NAME" ] || [ "$USER_NAME" = "root" ]; then
  echo "error: could not resolve a non-root user for the grant; refusing to install." >&2
  exit 1
fi

# Keep the username out of sed and shell-source contexts. macOS account short names should
# already fit this set; refusing anything else makes the sudoers identity unambiguous.
if [[ ! "$USER_NAME" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "error: unsafe account short name; refusing to create a sudoers rule." >&2
  exit 1
fi

# Source of truth for the grant line: the repo template if present, else the identical
# inline string (when this script ships inside the .app bundle, no template is alongside).
TEMPLATE="$SCRIPT_DIR/sleepless.sudoers.template"
if [ -f "$TEMPLATE" ]; then
  GRANT="$(sed "s/__USER__/$USER_NAME/" "$TEMPLATE")"
else
  GRANT="$USER_NAME ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset displaysleepnow"
fi

echo "Sleepless will install this passwordless grant at $SUDOERS_DST (root:wheel, 0440):"
echo ""
echo "    $GRANT"
echo ""
echo "It permits ONLY turning lid-close sleep on/off and turning the display off. Nothing else."
if [ "${1:-}" != "--yes" ] && [ "${1:-}" != "-y" ]; then
  read -r -p "Continue? [y/N] " reply
  case "$reply" in [yY]*) ;; *) echo "Aborted."; exit 1 ;; esac
fi

# Generate, validate, and atomically publish the rule entirely inside a root-only directory.
# This avoids validating one user-writable file and installing different raced contents.
sudo /bin/bash -c '
  set -euo pipefail
  user="$1"; dst="$2"
  tmp="$(mktemp /etc/sudoers.d/.sleepless.XXXXXX)"
  trap '\''rm -f "$tmp"'\'' EXIT
  printf "%s ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset displaysleepnow\n" "$user" > "$tmp"
  chown root:wheel "$tmp"
  chmod 0440 "$tmp"
  /usr/sbin/visudo -cf "$tmp" >/dev/null
  mv -f "$tmp" "$dst"
  trap - EXIT
  /usr/sbin/visudo -c >/dev/null
' _ "$USER_NAME" "$SUDOERS_DST"
echo "✅ grant installed and sudoers parses cleanly ($SUDOERS_DST)."
echo "   Toggle Sleepless from the menu bar; it will no longer need a password."
