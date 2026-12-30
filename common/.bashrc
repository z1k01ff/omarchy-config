# Omarchy environment (OMARCHY_PATH + PATH), needed even for non-interactive shells
[[ -r /usr/share/omarchy/default/bash/env-bootstrap ]] && source /usr/share/omarchy/default/bash/env-bootstrap

# If not running interactively, don't do anything else (leave this above the rc source)
[[ $- != *i* ]] && return

# All the default Omarchy aliases and functions
# (don't mess with these directly, just overwrite them here!)
source "$OMARCHY_PATH/default/bash/rc"

# Add your own exports, aliases, and functions here.
#
# Make an alias for invoking commands you use constantly
# alias p='python'

# bun (delegatus)
export BUN_INSTALL="$HOME/.bun"
case ":$PATH:" in *":$BUN_INSTALL/bin:"*) ;; *) export PATH="$BUN_INSTALL/bin:$PATH" ;; esac

# English layout while sudo asks for a password
sudo() {
  if [[ -t 0 && -n $HYPRLAND_INSTANCE_SIGNATURE ]] && ! command sudo -n -v 2>/dev/null; then
    (~/.local/bin/english-layout sudo "$(tty | sed 's|^/dev/||')" >/dev/null 2>&1 &)
  fi
  command sudo "$@"
}
