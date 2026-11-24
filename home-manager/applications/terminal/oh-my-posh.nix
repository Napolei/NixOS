# oh-my-posh prompt from a theme file (prompt.ohMyPosh in vars.nix): a file
# in home-manager/oh-my-posh/, copied to ~/.config/oh-my-posh/, or a theme
# that comes with oh-my-posh. JSON files there get the theme colours
# (theme.nix: prompt) as the palette p:<name>; a palette in the file wins.
# The waiting prompt's time can update each minute (prompt.ohMyPosh.liveClock).
# Active when prompt.engine is "oh-my-posh" and oh-my-posh is installed
# system-wide (applications/terminal/oh-my-posh).
# https://ohmyposh.dev/docs/configuration/general

{ config, lib, vars, ... }:

let
  themeLib = import ../../theme-lib.nix { inherit lib vars; };
  cfg = vars.prompt.ohMyPosh;

  palette = lib.mapAttrs (name: hex: "#${hex}") (themeLib.promptColors themeLib.palette);

  # Theme name -> how bash finds the config: a file in ~/.config/oh-my-posh,
  # or a theme in the share folder of the installed oh-my-posh ("agnoster" or
  # "agnoster.omp.json")
  local = name: builtins.pathExists (../../oh-my-posh + "/${name}");
  configPath = name:
    if local name then
      ''"''${XDG_CONFIG_HOME:-$HOME/.config}"/oh-my-posh/${name}''
    else
      ''"$(dirname "$(readlink -f "$(command -v oh-my-posh)")")"/../share/oh-my-posh/themes/${lib.removeSuffix ".omp.json" name}.omp.json'';

  # The local theme files, JSON ones with the palette merged in
  configFile = name: {
    name = "oh-my-posh/${name}";
    value =
      let file = ../../oh-my-posh + "/${name}";
      in if lib.hasSuffix ".json" name then
        let theme = builtins.fromJSON (builtins.readFile file);
        in { text = builtins.toJSON (theme // { palette = palette // (theme.palette or { }); }); }
      else
        { source = file; };
  };

  # Redraws the waiting prompt at each new minute, so its time segment stays
  # current (prompt.ohMyPosh.liveClock). bash has no timer for the prompt:
  # the prompt is rendered once per command, its screen position read from
  # the terminal, and a background loop rewrites that line in place (cursor
  # saved and restored) with the new time until a command starts (PS0).
  # Ctrl+L moves the prompt to the top, so it reads the position again.
  liveClock = ''
    if [[ ''${TERM_PROGRAM-} != vscode && -t 1 ]]; then
      _omp_clock_tty=$(tty)
      _omp_clock_pid=
      _omp_clock_ran=0

      _omp_clock_now() { printf -v "$1" '%(${cfg.clockFormat})T' -1; }

      # Arguments: row, column, time shown, prompt line
      _omp_clock_loop() {
        local row=$1 col=$2 time=$3 line=$4 now sec
        while kill -0 $$ 2>/dev/null; do
          printf -v sec '%(%S)T' -1
          sleep $((60 - 10#$sec))
          _omp_clock_now now
          [[ $now == "$time" ]] && continue
          [[ $line == *"$time"* ]] || return
          line=''${line/"$time"/"$now"} time=$now
          printf '\e7\e[%d;%dH%s\e8' "$row" "$col" "$line" >"$_omp_clock_tty" || return
        done
      }

      _omp_clock_stop() {
        [[ -n $_omp_clock_pid ]] && kill "$_omp_clock_pid" 2>/dev/null
        _omp_clock_pid=
      }

      # Starts the loop for the prompt at the cursor (column 1 with an argument)
      _omp_clock_start() {
        local row col oldstty line
        _omp_clock_stop
        oldstty=$(stty -g)
        stty raw -echo min 0
        IFS=';' read -rsdR -t 1 -p $'\e[6n' row col
        stty "$oldstty"
        row=''${row#*[}
        col=''${1:-$col}
        [[ $row =~ ^[0-9]+$ && $col =~ ^[0-9]+$ ]] || return
        line=''${_omp_clock_line//[$'\001\002']/}
        _omp_clock_pid=$( (_omp_clock_loop "$row" "$col" "$_omp_clock_time" "$line" </dev/null >/dev/null 2>&1 & echo $!) )
      }

      # After oh-my-posh's hook: renders the prompt here instead of in PS1, to
      # know the line the loop rewrites
      _omp_clock_hook() {
        local status=$? before
        # PS0 stopped the loop of the previous prompt
        ((_omp_clock_ran)) && _omp_clock_pid=
        _omp_clock_ran=0
        if [[ $PS1 == '$(_omp_get_primary)' ]]; then
          _omp_clock_now before
          _omp_clock_line=$(_omp_get_primary)
          _omp_clock_now _omp_clock_time
          # Rendered just before a new minute: the earlier time
          [[ $_omp_clock_line == *"$_omp_clock_time"* ]] || _omp_clock_time=$before
          PS1='${"$"}{_omp_clock_line}'
          _omp_clock_start
        fi
        return $status
      }

      PROMPT_COMMAND+=(_omp_clock_hook)
      # Stops the loop before the command runs; the arithmetic sets the flag in
      # this shell, the command substitution runs in a subshell
      PS0+='$(_omp_clock_stop)${"$"}{_omp_clock_ran:0:$((_omp_clock_ran=1,0))}'

      # Ctrl+L: clear the screen, then read the position of the prompt again
      bind '"\C-x\C-l": clear-screen'
      bind -x '"\C-x\C-t": _omp_clock_start 1'
      bind '"\C-l": "\C-x\C-l\C-x\C-t"'
    fi
  '';
in
lib.mkIf (vars.prompt.engine == "oh-my-posh") {
  xdg.configFile = builtins.listToAttrs (map configFile (lib.filter local (lib.unique [ cfg.theme cfg.jetbrainsTheme ])));

  programs.bash.initExtra = ''
    # Only when oh-my-posh is installed system-wide
    if command -v oh-my-posh >/dev/null; then
      if [[ ''${TERMINAL_EMULATOR-} == JetBrains-JediTerm ]]; then
        eval "$(oh-my-posh init bash --config ${configPath cfg.jetbrainsTheme})"
      else
        eval "$(oh-my-posh init bash --config ${configPath cfg.theme})"
      fi
      ${lib.optionalString (cfg.liveClock or false) liveClock}
    fi
  '';

  programs.bash.bashrcExtra = ''
    # Automatically activate Poetry environments
    if [[ $- == *i* ]] && \
       [[ -f "pyproject.toml" ]] && \
       command -v poetry >/dev/null 2>&1 && \
       [[ -z "$VIRTUAL_ENV" ]]; then

        VENV_PATH=$(poetry env info --path 2>/dev/null)

        if [[ -f "$VENV_PATH/bin/activate" ]]; then
            source "$VENV_PATH/bin/activate"
        fi

        unset VENV_PATH
    fi
  '';
}
