# vim:ft=zsh
#
# Compatibility shim: with the current integration model, cmdr restores
# ZDOTDIR in .zshenv so this file should never be reached. If it is, restore
# ZDOTDIR and behave like vanilla zsh by sourcing the user's .zshrc.

if [[ -n "${GHOSTTY_ZSH_ZDOTDIR+X}" ]]; then
    builtin export ZDOTDIR="$GHOSTTY_ZSH_ZDOTDIR"
    builtin unset GHOSTTY_ZSH_ZDOTDIR
elif [[ -n "${CMDR_ZSH_ZDOTDIR+X}" \
   && "$CMDR_ZSH_ZDOTDIR" != "${CMDR_SHELL_INTEGRATION_DIR:-}" \
   && "$CMDR_ZSH_ZDOTDIR" != */Contents/Resources/shell-integration ]]; then
    builtin export ZDOTDIR="$CMDR_ZSH_ZDOTDIR"
    builtin unset CMDR_ZSH_ZDOTDIR
else
    builtin unset ZDOTDIR
    builtin unset CMDR_ZSH_ZDOTDIR
fi

builtin typeset _cmdr_file="${ZDOTDIR-$HOME}/.zshrc"
[[ ! -r "$_cmdr_file" ]] || builtin source -- "$_cmdr_file"
builtin unset _cmdr_file
