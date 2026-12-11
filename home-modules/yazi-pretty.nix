# Home Manager module: yazi with pretty previews and no persistent preview cache.
{ config, pkgs, lib, inputs, flakeRoot, ... }:
let
  src = flakeRoot + "/yazi";

  # The renderers' scripts, on yazi's PATH.
  prettyBin = pkgs.runCommand "yazi-pretty-bin" { } ''
    mkdir -p $out/bin
    cp ${src + "/bin/pretty-render"} $out/bin/pretty-render
    cp ${src + "/bin/md-page.lua"} $out/bin/md-page.lua
    cp ${src + "/bin/sqlite-peek"} $out/bin/sqlite-peek
    cp ${src + "/bin/yazi-session"} $out/bin/yazi-session
    chmod +x $out/bin/pretty-render $out/bin/sqlite-peek $out/bin/yazi-session
  '';

  # yazi's development version, from its own flake (input `yazi` in flake.nix, pinned to a commit).
  # The 26.9.1 release does not know Rex and falls back to a driver that places a picture one cell
  # at a time: 18,866 placements and about 1 s for a full-height preview (measured 2026-12-10,
  # ~/.claude/wayfinder/pi-harness/findings/yazi-pretty.md, Round 3). Main knows Rex.
  # Go back to pkgs.yazi once a release with the Rex brand reaches nixpkgs, and drop the input.
  # Its wrapper already has ffmpeg, poppler-utils, resvg, imagemagick and jq on PATH.
  yaziFull = inputs.yazi.packages.${pkgs.stdenv.hostPlatform.system}.yazi.override {
    runtimeDeps = ps: ps ++ (with pkgs; [
      prettyBin graphviz d2 librsvg gnuplot pandoc typst file
      yq-go delta chawan bat sqlite
      (callPackage (flakeRoot + "/pkgs/merman-cli.nix") { })
    ]);
  };

  # `yazi` runs through yazi-session: one temp folder per yazi, deleted when it exits.
  # `ya` gets the variable too, or yazi.toml's cache_dir would create a literal
  # "$YAZI_PRETTY_SESSION/thumbs" folder in the current directory (measured, round 2).
  yaziSession = pkgs.symlinkJoin {
    name = "yazi-session";
    paths = [ yaziFull ];
    postBuild = ''
      rm $out/bin/yazi $out/bin/ya
      cat > $out/bin/yazi <<EOF
      #!/bin/bash
      YAZI_REAL=${yaziFull}/bin/yazi exec ${prettyBin}/bin/yazi-session "\$@"
      EOF
      cat > $out/bin/ya <<EOF
      #!/bin/bash
      t=\''${TMPDIR:-/tmp}
      export YAZI_PRETTY_SESSION=\''${YAZI_PRETTY_SESSION:-\''${t%/}/yazi-pretty.\$\$}
      exec ${yaziFull}/bin/ya "\$@"
      EOF
      chmod +x $out/bin/yazi $out/bin/ya
    '';
  };
in
{
  programs.yazi = {
    enable = true;
    package = yaziSession;
    enableZshIntegration = true;
    shellWrapperName = "y";
    plugins.piper = pkgs.yaziPlugins.piper;
    plugins.pretty = src + "/pretty.yazi";
    settings = {
      mgr.ratio = [ 1 3 4 ];
      preview = {
        # yazi shrinks every picture to max_width x max_height and never enlarges one.
        # A full-height preview column on Jason's display is 1474 x 3243 px.
        max_width = 4000;
        max_height = 4000;
        # yazi expands $VARS here. yazi-session sets it; the `ya` wrapper above too.
        cache_dir = "$YAZI_PRETTY_SESSION/thumbs";
        image_delay = 0;
      };
      opener = {
        edit = [ { run = "hx %s"; block = true; desc = "helix"; for = "unix"; } ];
        view-md = [ { run = "mcat --theme nord --md-image all -p %s1"; block = true; desc = "mcat (rendered, pager)"; for = "unix"; } ];
        view-img = [ { run = "mcat -I %s1"; block = true; desc = "mcat viewer (+/- zoom, arrows pan, q quits)"; for = "unix"; } ];
        view-pdf = [ { run = "tdf %s1"; block = true; desc = "tdf"; for = "unix"; } ];
        view-csv = [ { run = "mcat --theme nord -p %s1"; block = true; desc = "mcat table (pager)"; for = "unix"; } ];
      };
      open.prepend_rules = [
        { url = "*.md"; use = [ "edit" "view-md" "reveal" ]; }
        { url = "*.csv"; use = [ "edit" "view-csv" "reveal" ]; }
        { url = "*.svg"; use = [ "view-img" "edit" "reveal" ]; }
        { mime = "image/*"; use = [ "view-img" "open" "reveal" ]; }
        { mime = "application/pdf"; use = [ "view-pdf" "open" "reveal" ]; }
      ];
      # yazi's own preloaders would write white first frames for files pretty previews itself.
      plugin.prepend_preloaders = [
        { mime = "video/*"; run = "noop"; }
        { mime = "image/gif"; run = "noop"; }
      ];
      plugin.prepend_previewers = [
        { url = "*.{dot,gv}"; run = "pretty dot"; }
        { url = "*.d2"; run = "pretty d2"; }
        { url = "*.{mmd,mermaid}"; run = "pretty mermaid"; }
        # gnuplot scripts stay text (G104): a script can run commands.
        { url = "*.dat"; run = "pretty gpdata"; }
        { url = "*.md"; run = "pretty md"; }
        { mime = "video/*"; run = "pretty video"; }
        { mime = "image/gif"; run = "pretty video"; }
        { url = "*.csv"; run = ''piper -- mcat -c -P --silent --theme nord --sc "''${w}x''${h}" "$1"''; }
        { url = "*.{yaml,yml}"; run = ''piper -- yq -C -P . "$1"''; }
        { url = "*.{diff,patch}"; run = ''piper -- delta --dark --paging=never --width="$w" <"$1"''; }
        { url = "*.{html,htm}"; run = ''piper -- cha -d -o "display.columns=$w" -o "display.format-mode=[\"bold\",\"italic\",\"underline\"]" "$1" </dev/null''; }
        { url = "*.{db,sqlite,sqlite3}"; run = ''piper -- sqlite-peek "$1"''; }
        { url = "*.log"; run = ''piper -- tail -n "$h" "$1" | bat -l log --color=always --style=plain --theme=Nord --wrap=never --paging=never''; }
      ];
    };
  };
}
