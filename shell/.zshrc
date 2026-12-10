# =============================================================================
# ~/.zshrc — interactive zsh configuration
# =============================================================================
#
# This is the file that actually shapes your shell. zsh is your login shell, so
# this runs for every terminal you open. (~/.bashrc only exists to hand bash
# sessions over to zsh — nothing in it is live.)
#
# zsh startup order:
#   ~/.zshenv    every zsh, even scripts   -> cargo env, GOPATH, ~/.local/bin
#   ~/.zprofile  login shells only         -> pipx + JetBrains Toolbox PATH
#   ~/.zshrc     interactive shells        -> this file
#
# ORDERING RULES — the two mistakes that are easy to make here:
#
#   1. `source $ZSH/oh-my-zsh.sh` installs its own keybindings and prompt.
#      Anything you set BEFORE that line gets overwritten. Custom bindkey and
#      prompt settings therefore live AFTER it.
#   2. fzf's key-bindings.zsh defines a function named `fzf-file-widget`. If you
#      source fzf after defining your own function of that name, fzf silently
#      replaces yours. fzf is therefore sourced BEFORE the custom widget below.
#
# Both of those were live bugs in an earlier version of this file: the custom
# Ctrl+F preview widget and the arrow-key history bindings were being defined
# and then immediately clobbered. The section order below is what keeps them
# working — if you reorganise this file, preserve it.
# -----------------------------------------------------------------------------


# =============================================================================
# 1. OH MY ZSH
# =============================================================================
# Framework providing the completion system, prompt themes and plugins.
# https://github.com/ohmyzsh/ohmyzsh/wiki

export ZSH="$HOME/.oh-my-zsh"

# Prompt theme. robbyrussell is omz's default: a ➜ arrow that turns red when the
# last command failed, the current directory, and git branch + dirty marker.
# Themes live in $ZSH/themes/. See https://github.com/ohmyzsh/ohmyzsh/wiki/Themes
ZSH_THEME="robbyrussell"

# Treat - and _ as interchangeable when completing, so typing `foo_bar` matches
# a `foo-bar` command. Requires case-sensitive completion to stay off.
HYPHEN_INSENSITIVE="true"

# Plugins to load from $ZSH/plugins/. Each one costs startup time, so this is
# kept minimal.
#   git                      ~150 git aliases plus branch/status completion.
#   zsh-autosuggestions      greys in a suggestion from history as you type;
#                            press -> (right arrow) to accept it.
#   zsh-syntax-highlighting  colours the command line live: green when the
#                            command exists, red when it does not.
#
# ORDER MATTERS for the last one. zsh-syntax-highlighting wraps every zle
# widget that exists at the moment it loads, so it must be LAST in this list —
# anything added after it will not be highlighted.
#
# Both are cloned into $ZSH/custom/plugins/ (update with `git -C <dir> pull`).
# Combined cost is roughly 15 ms of startup.
plugins=(git zsh-autosuggestions zsh-syntax-highlighting)

# The two interactive plugins are appended only when a real terminal is
# attached. Both drive zle (the zsh line editor), which does not exist in a
# shell that is interactive but has no tty -- `zsh -ic 'cmd' | other`. Loading
# them there is wasted work with no possible effect.
#
# Note: this does NOT silence the two "can't change option: zle" lines that
# such shells print to stderr. That warning is older than these plugins (it
# reproduces on a plugin-free .zshrc) and comes from the oh-my-zsh / zoxide
# init in a no-tty interactive shell. It is invisible in a real terminal.
if [[ -t 0 && -t 1 ]]; then
	plugins+=(zsh-autosuggestions zsh-syntax-highlighting)
fi

# yazi ships shell completions into ~/.local/share/zsh/site-functions rather
# than the oh-my-zsh tree, so `omz update` can't wipe them. fpath (the search
# path for completion functions) has to grow BEFORE oh-my-zsh runs compinit,
# because compinit only scans fpath once.
fpath=("$HOME/.local/share/zsh/site-functions" $fpath)

# Loads the framework: runs compinit, applies the theme, sources the plugins.
# Everything above this line is configuration read by this script; everything
# below it is layered on top of what the framework set up.
source $ZSH/oh-my-zsh.sh


# =============================================================================
# 2. FZF — fuzzy finder
# =============================================================================
# Sourced here, after oh-my-zsh but before the custom widget below, for the
# reason given in the header: this file defines `fzf-file-widget` and would
# overwrite a custom definition that came first.
#
# ~/.fzf.zsh adds ~/.fzf/bin to PATH and sources fzf's completion and
# key-binding scripts. Stock bindings: Ctrl+T paste file path, Ctrl+R search
# history, Alt+C cd into a directory.
[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

# Back fzf with fd instead of the default `find`. fd is faster, respects
# .gitignore (so node_modules and build output stay out of results), and
# --strip-cwd-prefix drops the "./" from every path.
if command -v fd >/dev/null; then
	export FZF_DEFAULT_COMMAND='fd --type f --hidden --strip-cwd-prefix --exclude .git'
	export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
fi

# Global fzf appearance.
#   --height=60%     open as a pane below the prompt, not a fullscreen takeover
#   --layout=reverse prompt at the top, results reading downward
#   --ctrl-/         toggle the preview pane on demand
export FZF_DEFAULT_OPTS="
  --height=60% --layout=reverse --border=rounded
  --preview-window=right:50%:wrap
  --bind='ctrl-/:toggle-preview'
"

# Ctrl+T preview: syntax-highlighted first 100 lines.
#
# NOTE the binary name. On Ubuntu the executable is `batcat`, not `bat` — the
# `bat` name here is a shell *alias*, and aliases do not exist inside the
# subshell fzf spawns to run a preview. This block therefore tests and calls
# batcat directly, and falls back to `cat` so the preview never comes up blank.
if command -v batcat >/dev/null; then
	export FZF_CTRL_T_OPTS="--preview 'batcat --style=numbers --color=always --line-range :100 {} 2>/dev/null || cat {}'"
elif command -v bat >/dev/null; then
	export FZF_CTRL_T_OPTS="--preview 'bat --style=numbers --color=always --line-range :100 {} 2>/dev/null || cat {}'"
fi

# Ctrl+R (history search) appearance. The preview is hidden by default and
# toggled with Ctrl+/ — useful for reading a long pasted command before running.
export FZF_CTRL_R_OPTS="
  --preview 'echo {}' --preview-window down:3:hidden:wrap
  --bind 'ctrl-/:toggle-preview'
  --color header:italic
  --header 'Enter to run, Ctrl+/ to preview'
"


# =============================================================================
# 3. KEYBINDINGS AND CUSTOM WIDGETS
# =============================================================================
# Everything here runs after both oh-my-zsh and fzf, so these definitions win.

# Ctrl+F — fuzzy-find a file below the current directory and insert its path at
# the cursor. Complements fzf's stock Ctrl+T with a larger window and a preview
# pane that is open by default.
#
# A zsh "widget" is a function the line editor (zle) can invoke. LBUFFER is the
# text left of the cursor; appending to it inserts without disturbing anything
# already typed to the right.
fzf-file-widget-preview() {
	local selected

	selected=$(
		# Prefer fd (fast, honours .gitignore); fall back to find.
		if command -v fd >/dev/null; then
			fd --type f --hidden --exclude .git
		else
			find . -type f -not -path '*/.git/*' 2>/dev/null
		fi |
			fzf \
				--height 70% \
				--layout=reverse \
				--border=rounded \
				--preview 'batcat --style=numbers --color=always --line-range=:200 {} 2>/dev/null || bat --style=numbers --color=always --line-range=:200 {} 2>/dev/null || cat {} 2>/dev/null || file {}' \
				--preview-window='right:60%'
	) || return  # non-zero exit means Esc/Ctrl+C — leave the line untouched

	LBUFFER="${LBUFFER}${selected#./}"  # ${...#./} strips a leading "./"
	zle reset-prompt                     # repaint the prompt fzf drew over
}

zle -N fzf-file-widget-preview  # register the function as a zle widget
bindkey '^F' fzf-file-widget-preview

# Up/Down search history for entries starting with what you have already typed.
# Type "git com", press Up, and you step only through matching commands.
#
# oh-my-zsh binds these to up-line-or-beginning-search by default, which does
# the same prefix search but also keeps the cursor at the end of the recalled
# line. These lines override that with the simpler history-search variants.
# Delete them to go back to omz's behaviour — it is arguably the better one.
bindkey "^[[A" history-search-backward
bindkey "^[[B" history-search-forward


# =============================================================================
# 4. PROMPT
# =============================================================================
# The live prompt comes from the robbyrussell theme set in section 1. Nothing is
# assigned here.
#
# This file previously carried:
#     PS1='\e[32mkairav/\A:\w\$\e[32m '
# which never took effect for two reasons: it sat above `source oh-my-zsh.sh`
# (which reassigns PS1), and the escapes are bash syntax. zsh does not expand
# \e, \A or \w in a prompt — it would have printed those six characters
# literally. The zsh spelling of the same idea, if you ever want it, is:
#
#     PROMPT='%F{green}kairav/%T:%~%#%f '
#
# with %F{green}/%f for colour, %T for HH:MM, %~ for the cwd and %# for the
# %/# privilege marker. Setting that would replace robbyrussell's prompt,
# including its git branch display.


# =============================================================================
# 5. ALIASES
# =============================================================================

# --- Modern coreutils replacements -------------------------------------------
# eza: Rust `ls` with git integration, tree mode and better default colours.
alias ls='eza'
alias lgs='ls && gs'
alias ll='eza -alF'  # long listing, dotfiles included, type indicators
alias la='eza -A'    # all entries except . and ..
alias l='eza -CF'    # brief multi-column listing
alias ff='fastfetch'

# --color=auto keeps colour on a terminal and drops it when piped, so escape
# codes never end up counted by `wc` or matched by a downstream grep.
alias grep='grep --color=auto'

# Ubuntu ships bat as `batcat`; the `bat` name belongs to another package.
# Remember this alias is interactive-only — scripts and fzf previews must call
# batcat directly (see the FZF_CTRL_T_OPTS note above).
# Only on systems that actually ship `batcat` (Ubuntu). On NixOS the binary is
# already called `bat`, and this alias would point it at a missing command.
command -v batcat >/dev/null && alias bat='batcat'

# zoxide's `z`: a cd that ranks directories by how often you visit them, so
# `cd proj` lands in ~/dev/some/deep/project once you have been there. Plain
# paths, `cd ..` and `cd -` all still work. Initialised in section 7.
alias cd='z'

# --- Application shortcuts ---------------------------------------------------
alias pdf='sioyek'       # keyboard-driven PDF reader, good for papers
alias gmd='ghostwriter'  # markdown editor with live preview

# --- General -----------------------------------------------------------------
alias cls='clear'
alias h='history'

# x86-64 assembly for a C file: -S stops after compilation, -fverbose-asm
# annotates instructions with the source variables they came from.
alias getasm='gcc -S -O2 -fverbose-asm'
# For RISC-V use the r5asm function in section 6 — it does considerably more.

# --- gocryptfs encrypted directory -------------------------------------------
# Mounts ./encrypted (ciphertext at rest) as ./unlocked (plaintext view).
# Both paths are relative, so cd to the directory containing them first.
alias unlockssd="gocryptfs ./encrypted ./unlocked"
alias lockssd="fusermount -u ./unlocked"  # unmount; ciphertext is untouched

# --- Git ---------------------------------------------------------------------
# The omz git plugin already provides gst/gaa/gcmsg/etc.; these are the shorter
# spellings you actually type. Defined after the plugin loads, so they win.
alias gs='git status'
alias ga='git add .'      # stages everything under CWD — check `gs` first
alias gc='git commit -m'  # usage: gc "message"
alias gp='git push'
alias gl='git pull'
alias gd='git diff'
alias gb='git branch'
alias gco='git checkout'


# =============================================================================
# 6. FUNCTIONS
# =============================================================================

# r5asm <file.c> — cross-compile C to RISC-V and open an interleaved C+asm view.
#
# Writes three files and opens the third, which is the interesting one: objdump
# -S interleaves each C line with the instructions it produced.
#
# -O0 is deliberate. With optimisation on, gcc reorders, inlines and deletes
# code until the mapping back to source is unreadable — which defeats the point.
r5asm() {
	if [ -z "$1" ]; then
		echo "Usage: r5asm <file.c>"
		return 1
	fi

	file="$1"
	base="${file%.c}"  # drop the .c to name the sibling outputs

	# Readable assembly, annotated with the originating variable names.
	riscv64-linux-gnu-gcc -S -O0 -g -fverbose-asm "$file" -o "${base}.s"

	# Executable with debug info — objdump needs it to interleave source.
	riscv64-linux-gnu-gcc -O0 -g "$file" -o "${base}.out"

	# -d disassembles; -S pulls the matching C lines in alongside.
	riscv64-linux-gnu-objdump -d -S "${base}.out" >"${base}.mix"

	echo "Generated:"
	echo "  ${base}.s   → verbose assembly"
	echo "  ${base}.mix → C + ASM (best for learning)"

	vim "${base}.mix"
}

# mkcd <dir> — create a directory tree and enter it.
#
# `builtin cd` is used rather than plain `cd` on purpose. zsh expands aliases
# when a function is *parsed*, and `alias cd='z'` above is already in effect by
# then, so a bare `cd` here would compile to `z` and route a brand-new directory
# through zoxide's ranking database. `builtin` bypasses both alias and function
# lookup and calls zsh's own cd.
mkcd() {
	mkdir -p "$1" && builtin cd "$1"
}

# pipinst <pkg> — pip install into the system Python.
#
# Ubuntu 24.04 marks its Python "externally managed" (PEP 668) and blocks pip
# installs that could collide with apt-managed packages. This flag overrides
# that guard. Fine for a throwaway; for anything you intend to keep, prefer a
# venv or `pipx install`, which cannot break system packages.
pipinst() {
	python -m pip install --break-system-packages "$@"
}

# y — yazi wrapper that leaves the shell in the directory you browsed to.
#
# yazi writes its final directory to the --cwd-file path on exit; this reads it
# and cd's there. Quitting with Q skips that write, so Q means "leave my shell
# where it was" and q means "follow me". `builtin cd` for the same reason as in
# mkcd: the `cd` alias would otherwise route this through zoxide.
function y() {
	local tmp cwd
	tmp="$(mktemp -t "yazi-cwd.XXXXXX")" || return
	yazi "$@" --cwd-file="$tmp"
	if IFS= read -r -d '' cwd <"$tmp" && [ -n "$cwd" ] && [ "$cwd" != "$PWD" ]; then
		builtin cd -- "$cwd" || return
	fi
	rm -f -- "$tmp"
}


# =============================================================================
# 7. BUILD NOTIFICATIONS
# =============================================================================
# Every build you start raises a mako notification when it finishes, so you can
# kick off a long compile, switch workspace, and be told when it lands. Two
# halves, sharing one sender:
#
#   * a preexec/precmd hook pair that fires automatically for the commands in
#     ZSH_BUILD_NOTIFY_CMDS below — make, cargo, gradle and friends;
#   * `notify-build <command…>`, which wraps one command explicitly, for
#     anything the list does not cover (a script, an ad-hoc pipeline).
#
# Rendering is mako's job (~/.config/mako/config): the app-name="Build" rule
# there makes a click focus the kitty window, and urgency=critical — which
# failures use — keeps the notification up until you dismiss it.

zmodload -i zsh/datetime   # defines $EPOCHSECONDS, used for the elapsed time

# First word of a command line worth notifying about, matched on the basename
# so that /usr/bin/make and ./gradlew both count. Add your own here.
typeset -ga ZSH_BUILD_NOTIFY_CMDS=(
	make cmake ninja meson bear
	cargo rustc
	gcc g++ clang clang++ zig
	go javac mvn gradle gradlew
	npm pnpm yarn bun tsc vite webpack esbuild
	just docker podman nix
)

# Successful builds faster than this stay quiet — you were still looking at the
# terminal when they finished. Failures always notify, however fast they were.
# Set to 0 to get a notification from every single build.
: ${ZSH_BUILD_NOTIFY_MIN_SECONDS:=10}

# 1 = also stay quiet when the terminal that started the build is the focused
# window. Costs one hyprctl call per notification, so it is off by default.
: ${ZSH_BUILD_NOTIFY_ONLY_UNFOCUSED:=0}

typeset -g _build_notify_label="" _build_notify_start=0

# _build_notify_send <exit-code> <label> [seconds] — the one place that talks to
# notify-send, so the hook and notify-build cannot drift apart.
_build_notify_send() {
	local code=$1 label=$2 secs=$3 took=""

	# No display means no notification daemon: a bare TTY, or an ssh session.
	[[ -n $WAYLAND_DISPLAY || -n $DISPLAY ]] || return

	if [[ -n $secs ]]; then
		if (( secs >= 60 )); then
			took="  ·  $(( secs / 60 ))m $(( secs % 60 ))s"
		else
			took="  ·  ${secs}s"
		fi
	fi

	if (( code == 0 )); then
		notify-send -a "Build" -u normal -i software-update-available \
			"Build succeeded" "${label}${took}"
	else
		notify-send -a "Build" -u critical -i dialog-error \
			"Build failed  (exit $code)" "${label}${took}"
	fi
}

# True when the window that owns this shell is the one you are looking at.
#
# hyprctl reports the pid of the *terminal*, not of the shell inside it, so a
# plain `$$` comparison never matches. Walk up the process tree instead: the
# terminal is one of our ancestors, so the active window owns us if its pid
# turns up on the way to init.
_build_notify_focused() {
	local apid p=$$
	apid=$(hyprctl activewindow -j 2>/dev/null |
		sed -n 's/.*"pid": *\([0-9]\{1,\}\).*/\1/p')
	[[ -n $apid ]] || return 1

	while [[ -n $p && $p != 1 ]]; do
		[[ $p == $apid ]] && return 0
		p=${$(grep -m1 '^PPid:' /proc/$p/status 2>/dev/null)##*[[:space:]]}
	done
	return 1
}

# Runs just before each command. Decides whether this one is a build, and if so
# remembers what to say about it; precmd below does the saying.
_build_notify_preexec() {
	_build_notify_label=""

	# (z) splits the line the way the shell itself would, honouring quotes.
	local -a words
	words=(${(z)1})

	# Skip anything that merely prefixes the real command, so `sudo make` and
	# `RUSTFLAGS=… cargo build` are recognised as make and cargo.
	while (( $#words )); do
		case $words[1] in
			*=*|sudo|doas|command|nohup|env|time|nice|ionice) shift words ;;
			*) break ;;
		esac
	done
	(( $#words )) || return

	# (Ie) is an exact-match index lookup: nonzero when the word is in the list.
	(( ${ZSH_BUILD_NOTIFY_CMDS[(Ie)${words[1]:t}]} )) || return

	_build_notify_label="${PWD:t}: $1"
	_build_notify_start=$EPOCHSECONDS
}

# Runs just before each prompt — including after a bare Enter, which is why the
# label is cleared on the way through: one notification per command, not per
# prompt.
_build_notify_precmd() {
	local code=$?   # must be the first line: zsh sets $? per precmd function
	[[ -n $_build_notify_label ]] || return

	local label=$_build_notify_label
	local secs=$(( EPOCHSECONDS - _build_notify_start ))
	_build_notify_label=""

	# 130 is Ctrl-C. You stopped it yourself, so you are already at the keyboard.
	(( code == 130 )) && return
	(( code == 0 && secs < ZSH_BUILD_NOTIFY_MIN_SECONDS )) && return
	(( ZSH_BUILD_NOTIFY_ONLY_UNFOCUSED )) && _build_notify_focused && return

	_build_notify_send $code "$label" $secs
}

autoload -Uz add-zsh-hook
add-zsh-hook preexec _build_notify_preexec
add-zsh-hook precmd  _build_notify_precmd

# notify-build <command…> — run one command and notify regardless of what it is
# or how long it took. For the things the list above does not know about:
#     notify-build ./scripts/deploy.sh
#     notify-build 'make 2>&1 | tee build.log'
#
# The argument is eval'd, so a quoted string may contain pipes and redirections;
# the flip side is that quoting inside an unquoted command line is re-parsed.
notify-build() {
	local start=$EPOCHSECONDS code
	eval "$*"
	code=$?
	_build_notify_send $code "${PWD:t}: $*" $(( EPOCHSECONDS - start ))
	return $code
}


# =============================================================================
# 8. TERMINAL TAB TITLES
# =============================================================================
# kitty's shell integration writes "~/dev/projects/foo/bar — zsh" into the title,
# so a row of tabs opened in one tree reads as a row of identical truncated
# paths. These two hooks write one short name instead: the directory's own name
# while you sit at the prompt, the command's own name while one runs.
#
# THREE FILES, ONE BEHAVIOUR. ~/.config/kitty/kitty.conf carries
# `shell_integration enabled no-title` so kitty stops writing its own title and
# leaves it to these hooks, and ~/.config/nvim/lua/config/options.lua sets
# 'titlestring' to the bare filename so an editor tab shows the file being
# edited. Change one of the three and the tab shows whatever the other two last
# wrote, which looks like a bug in the wrong place.
#
# OSC 2 is the window title; kitty's tab title follows it.
#
# THE GUARD IS TWO CONDITIONS, NOT ONE. $KITTY_WINDOW_ID alone does not mean
# "directly in kitty": tmux seeds its server environment from whichever client
# started it and its `update-environment` list does not clear that variable, so
# every shell inside tmux inherits it and would fight tmux over the title. $TMUX
# is the condition that actually excludes tmux. A plain TTY and an inbound ssh
# session have neither and are left alone either way.
#
# DISABLE_AUTO_TITLE stands down oh-my-zsh's own title writers. termsupport.zsh
# registers omz_termsupport_precmd and omz_termsupport_preexec, and without this
# there are two writers per hook with the winner decided by registration order,
# which is not something to rely on. Setting it this late still works: both
# functions test it on every call (`[[ "${DISABLE_AUTO_TITLE:-}" != true ]] ||
# return 0`), so they stay registered and return immediately rather than never
# being added. Check that line in ~/.oh-my-zsh/lib/termsupport.zsh still looks
# like that after an oh-my-zsh update.
DISABLE_AUTO_TITLE=true

if [[ -n $KITTY_WINDOW_ID && -z $TMUX ]]; then
	# printf, not `print -n`: printf expands escapes in the FORMAT only, so \e and
	# \a work while a directory or command name containing a backslash is passed
	# through untouched. `print -n "\e]2;$1\a"` expanded escapes in $1 too, which
	# let a filename inject bytes into the control sequence.
	_kitty_set_title() { printf '\e]2;%s\a' "$1" }

	_kitty_title_precmd() {
		local name=${PWD:t}
		# ${PWD:t} is empty at / and says "kairav" at $HOME, neither of which is
		# what you call those two places.
		[[ $PWD == $HOME ]] && name="~"
		[[ -z $name ]] && name="/"
		_kitty_set_title "$name"
	}

	# $1 is the line as typed. (z) splits it into shell words and :t takes the
	# basename of the first, so `sudo apt ...` stays `sudo` and
	# `./scripts/deploy.sh --now` becomes `deploy.sh`.
	#
	# ssh is the exception: a row of tabs all reading `ssh` is the problem this
	# whole section exists to fix, so the destination is kept. The first argument
	# that is not an option and not the value of one is the host; -o, -p, -i, -l
	# and friends take a value, which must not be mistaken for it.
	_kitty_title_preexec() {
		local -a words=( ${(z)1} )
		local first=${words[1]:t}
		if [[ $first == ssh ]]; then
			local -i i=2 skip=0
			for (( ; i <= $#words; i++ )); do
				if (( skip )); then
					skip=0
				elif [[ ${words[i]} == -[bcDEeFIiJLlmOopQRSWw] ]]; then
					skip=1
				elif [[ ${words[i]} != -* ]]; then
					_kitty_set_title "ssh ${${words[i]}##*@}"
					return
				fi
			done
		fi
		_kitty_set_title "$first"
	}

	add-zsh-hook precmd  _kitty_title_precmd
	add-zsh-hook preexec _kitty_title_preexec
fi


# =============================================================================
# 9. TOOLCHAINS, PATH AND ENVIRONMENT
# =============================================================================
#
# NOTE: several entries below are already exported by ~/.zshenv and ~/.zprofile,
# which run first. zsh does not deduplicate PATH by default, so ~/.local/bin
# currently appears six times. It is harmless but it does mean six stat() calls
# per directory on every command lookup. To collapse duplicates, add:
#     typeset -U path PATH
# near the top of ~/.zshenv — the -U (unique) flag makes zsh drop repeats
# automatically, keeping the first occurrence.

# --- Default editor ----------------------------------------------------------
# Consulted by git (commit messages, interactive rebase), crontab -e, sudoedit,
# less's `v` key, and most TUI programs. Both names are set because tools are
# inconsistent about which they read: conventionally VISUAL is for full-screen
# editors and EDITOR for line editors, and anything modern checks VISUAL first.
#
# Without these, git falls back to whatever the distro picked — usually nano.
export EDITOR="nvim"
export VISUAL="nvim"

# Route `git diff`/`git log` through the same pager as everything else, with
# colour preserved (-R) and no paging for output that fits on one screen (-F).
export LESS="-RF"

# --- Autosuggestion appearance -----------------------------------------------
# The grey used for the ghost text from zsh-autosuggestions. 8 is the terminal's
# "bright black"; raise toward 10-12 if it is too dim to read against the
# kitty background, lower it if the suggestion is distracting.
ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE="fg=8"
# Suggest from history only. The default also runs the completion engine, which
# is noticeably slower on every keystroke in a large repository.
ZSH_AUTOSUGGEST_STRATEGY=(history)
# Do not try to suggest against an enormous pasted buffer.
ZSH_AUTOSUGGEST_BUFFER_MAX_SIZE=20

# --- Java --------------------------------------------------------------------
# default-java is a symlink managed by update-alternatives, so this keeps
# pointing at whichever JDK is current instead of a hardcoded version.
export JAVA_HOME=/usr/lib/jvm/default-java
export PATH=$JAVA_HOME/bin:$PATH

# --- pipx --------------------------------------------------------------------
# pipx installs Python CLI tools into isolated venvs and shims them here.
export PATH="$PATH:/home/kairav/.local/bin"

# --- Node / nvm --------------------------------------------------------------
# nvm manages multiple Node versions side by side. Sourcing nvm.sh defines the
# `nvm` function and puts the selected version's bin directory on PATH.
#
# LAZY-LOADED. Sourcing nvm.sh eagerly cost ~860 ms of a ~970 ms shell startup
# — mostly nvm_auto resolving and activating the default Node version. Since
# most shells never touch Node at all, that was paid on every terminal for
# nothing.
#
# Instead, each Node-related command starts life as a small stub function. The
# first time you call any of them, the stub deletes all the stubs, sources the
# real nvm.sh, and re-runs your command through the real binary. From then on
# the shell behaves exactly as if nvm had been loaded at startup.
#
# Measured: 0.97 s -> 0.11 s. The one-time cost moves to your first `node`
# call in a given shell, where it is ~0.5 s and unnoticeable next to whatever
# you are actually running.
#
# If you ever need nvm loaded eagerly (a script that greps the environment for
# it, say), just call `nvm --version` first, or restore the two plain lines:
#     [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
#     [ -s "$NVM_DIR/bash_completion" ] && . "$NVM_DIR/bash_completion"
export NVM_DIR="$HOME/.nvm"

# Put the default Node version's bin on PATH directly, without sourcing nvm.sh
# (~0 ms), so globally installed CLIs — opencode, openclaw, tsc, tsx, … — resolve
# in every shell. The lazy stubs below are unaffected: they still load real nvm
# on first use, and a later `nvm use` prepends its own path, so it still wins.
#
# Everything nvm-related is skipped when nvm is not installed (NixOS provides
# node/npm system-wide instead): without this guard `$(<.../alias/default)`
# prints "no such file" on every shell start, and the stubs below would shadow
# the system node for nothing.
if [ -s "$NVM_DIR/nvm.sh" ]; then
_nvm_bin=("$NVM_DIR"/versions/node/v$(<"$NVM_DIR/alias/default")*/bin(Nn))
(( $#_nvm_bin )) && export PATH="${_nvm_bin[-1]}:$PATH"
unset _nvm_bin

_nvm_load() {
	# Remove every stub first, so the real definitions from nvm.sh win and a
	# failed load cannot leave us recursing into ourselves.
	unset -f nvm node npm npx corepack yarn pnpm 2>/dev/null
	[ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
	[ -s "$NVM_DIR/bash_completion" ] && . "$NVM_DIR/bash_completion"
}

# One stub per command. Each one loads nvm, then hands off to whatever that
# name now resolves to.
for _nvm_cmd in nvm node npm npx corepack yarn pnpm; do
	eval "${_nvm_cmd}() { _nvm_load; command -v ${_nvm_cmd} >/dev/null && ${_nvm_cmd} \"\$@\"; }"
done
unset _nvm_cmd
fi

# --- Other toolchains --------------------------------------------------------
# ~/bin was merged into ~/.local/bin, which .zshenv already puts on PATH.
export PATH="/opt/zig:$PATH"                   # Zig compiler, manual install
export PATH="$HOME/.local/opt/godot:$PATH"     # Godot engine, manual install

# Lets Ollama offload model layers onto the Intel integrated GPU rather than
# running purely on CPU.
export OLLAMA_IGPU_ENABLE=1

# Caps opencode's per-response output. Keeps replies short and cheap; raise it
# if you find answers getting truncated mid-thought.
export OPENCODE_EXPERIMENTAL_OUTPUT_TOKEN_MAX=4096

# config_backup.py lives here — the script `just backup` drives.
export PATH=$PATH:/home/kairav/.local/share/config-backup/

# --- zoxide ------------------------------------------------------------------
# Defines the `z` function that `alias cd='z'` above points at, and installs the
# hook that records each directory you visit. Must come after PATH is settled so
# the zoxide binary in ~/.local/bin is findable.
eval "$(zoxide init zsh --cmd z)"

# KDE Connect: Galaxy S25+ device id (used by kdeconnect-cli -d and gdbus paths)
export KDEPHONE=26a9e7fafbb64e419200c54385669f33

# KDE Connect phone browsing.
#
# WHY A FUNCTION AND NOT JUST startBrowsing
#   kdeconnect 23.08.5's startBrowsing() opens mountPoint() -- the mount ROOT --
#   but Android scoped storage lets the app enumerate only the directory it was
#   granted. The root, /storage and /storage/emulated are all traversable yet
#   readdir-empty, so the file manager opens and truthfully reports "folder is
#   empty". The listable root is what getDirectories() advertises
#   (/storage/emulated/0, "Internal storage"), so ask for that instead of
#   hardcoding it -- the path changes if the phone exposes an SD card too.
#
#   Also: an unset $KDEPHONE silently builds ".../devices//sftp", which fails as
#   "not a valid object path" rather than as an obvious unset-variable error,
#   hence the explicit guard.
phone-browse() {
    local dev=${1:-$KDEPHONE}
    if [[ -z $dev ]]; then
        print -u2 "phone-browse: no device id; set \$KDEPHONE or pass one"
        return 1
    fi
    local obj=/modules/kdeconnect/devices/$dev/sftp
    if ! gdbus call --session --dest org.kde.kdeconnect --object-path "$obj" \
            --method org.kde.kdeconnect.device.sftp.mountAndWait >/dev/null 2>&1; then
        print -u2 "phone-browse: mount failed (is the phone reachable?)"
        return 1
    fi
    local dir
    dir=$(gdbus call --session --dest org.kde.kdeconnect --object-path "$obj" \
            --method org.kde.kdeconnect.device.sftp.getDirectories 2>/dev/null |
          python3 -c "import sys,re; m=re.findall(r\"'(/[^']+)':\", sys.stdin.read()); print(m[0] if m else '')")
    if [[ -z $dir ]]; then
        print -u2 "phone-browse: phone advertised no directories"
        return 1
    fi
    # NOT xdg-open: antigravity.desktop in ~/.local/share/applications declares
    # inode/directory, so it won the default-handler slot and xdg-open launched
    # the editor instead of a file manager. Electron editors register that to
    # make "Open Folder" work. Pick a real file manager explicitly instead of
    # depending on a mime default that any installed app can steal.
    local fm
    for fm in nautilus nemo thunar dolphin pcmanfm; do
        if command -v "$fm" >/dev/null 2>&1; then
            print "opening $dir with $fm"
            setsid "$fm" "$dir" >/dev/null 2>&1 &
            return 0
        fi
    done
    print -u2 "phone-browse: no file manager found; the path is $dir"
    return 1
}

phone-unmount() {
    local dev=${1:-$KDEPHONE}
    [[ -n $dev ]] || { print -u2 "phone-unmount: no device id"; return 1 }
    gdbus call --session --dest org.kde.kdeconnect \
        --object-path /modules/kdeconnect/devices/$dev/sftp \
        --method org.kde.kdeconnect.device.sftp.unmount
}
# API keys live in ~/.config/secrets.env: this file is mirrored to a PUBLIC repo.
[[ -f ~/.config/secrets.env ]] && source ~/.config/secrets.env

# bun completions
[ -s "/home/kairav/.bun/_bun" ] && source "/home/kairav/.bun/_bun"
