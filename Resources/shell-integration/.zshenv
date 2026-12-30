# vim:ft=zsh
#
# cmdr ZDOTDIR bootstrap for zsh.
#
# GhosttyKit already uses a ZDOTDIR injection mechanism for zsh (setting ZDOTDIR
# to Ghostty's integration dir). cmdr also needs to run its integration, but
# we must restore the user's real ZDOTDIR immediately so that:
# - /etc/zshrc sets HISTFILE relative to the real ZDOTDIR/HOME (shared history)
# - zsh loads the user's real .zprofile/.zshrc normally (no wrapper recursion)
#
# We restore ZDOTDIR from (in priority order):
# - GHOSTTY_ZSH_ZDOTDIR (set by GhosttyKit when it overwrote ZDOTDIR)
# - CMDR_ZSH_ZDOTDIR (set by cmdr when it overwrote a user-provided ZDOTDIR)
# - unset (zsh treats unset ZDOTDIR as $HOME)

# Move the one-shot welcome-banner token path out of the environment before
# user startup files run, so children they exec (tmux, another shell) do not
# inherit it. cmdr-zsh-integration.zsh consumes the shell-local copy.
if [[ -n "${CMDR_SHOW_WELCOME_FILE:-}" ]]; then
    builtin typeset -g _CMDR_BOOTSTRAP_WELCOME_FILE="$CMDR_SHOW_WELCOME_FILE"
    builtin unset CMDR_SHOW_WELCOME_FILE
fi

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

{
    # zsh treats unset ZDOTDIR as if it were HOME. We do the same.
    builtin typeset _cmdr_file="${ZDOTDIR-$HOME}/.zshenv"
    [[ ! -r "$_cmdr_file" ]] || builtin source -- "$_cmdr_file"

    if [[ -o interactive \
       && -z "${ZSH_EXECUTION_STRING:-}" \
       && "${CMDR_SHELL_INTEGRATION:-1}" != "0" \
       && -n "${CMDR_SHELL_INTEGRATION_DIR:-}" \
       && -r "${CMDR_SHELL_INTEGRATION_DIR}/cmdr-zsh-integration.zsh" \
       && "${TERM:-}" == "xterm-256color" \
       && -z "${CMDR_ZSH_RESTORE_TERM:-}" ]]; then
        # Keep startup TERM-compatible prompt/theme selection during shell init,
        # then restore the managed xterm-256color identity before the first
        # interactive command executes.
        builtin export CMDR_ZSH_RESTORE_TERM="$TERM"
        builtin export TERM="xterm-ghostty"
        builtin typeset -g _CMDR_DELAY_TERM_RESTORE_UNTIL_FIRST_PROMPT=1
    fi
} always {
    if [[ -o interactive ]]; then
        # We overwrote GhosttyKit's injected ZDOTDIR, so manually load Ghostty's
        # zsh integration if available.
        #
        # We can't rely on GHOSTTY_ZSH_ZDOTDIR here because Ghostty's own zsh
        # bootstrap unsets it before chaining into this cmdr wrapper.
        if [[ "${CMDR_LOAD_GHOSTTY_ZSH_INTEGRATION:-0}" == "1" ]]; then
            if [[ -n "${CMDR_SHELL_INTEGRATION_DIR:-}" ]]; then
                builtin typeset _cmdr_ghostty="$CMDR_SHELL_INTEGRATION_DIR/ghostty-integration.zsh"
            fi
            if [[ ! -r "${_cmdr_ghostty:-}" && -n "${GHOSTTY_RESOURCES_DIR:-}" ]]; then
                builtin typeset _cmdr_ghostty="$GHOSTTY_RESOURCES_DIR/shell-integration/zsh/ghostty-integration"
            fi
            [[ -r "$_cmdr_ghostty" ]] && builtin source -- "$_cmdr_ghostty"
        fi

        # Load cmdr integration (unless disabled)
        if [[ "${CMDR_SHELL_INTEGRATION:-1}" != "0" && -n "${CMDR_SHELL_INTEGRATION_DIR:-}" ]]; then
            builtin typeset _cmdr_integ="$CMDR_SHELL_INTEGRATION_DIR/cmdr-zsh-integration.zsh"
            [[ -r "$_cmdr_integ" ]] && builtin source -- "$_cmdr_integ"
        fi
    fi

    builtin unset _cmdr_file _cmdr_ghostty _cmdr_integ _CMDR_BOOTSTRAP_WELCOME_FILE
}
