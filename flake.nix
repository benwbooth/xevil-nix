{
  description = "XEvil - A side-view, single or network-multiplayer, fast-action, kill-everything game";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = inputs@{ self, nixpkgs, flake-utils }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};

        # Create a merged font directory with both fonts and aliases
        xevilFonts = pkgs.runCommand "xevil-fonts" {
          nativeBuildInputs = [ pkgs.mkfontscale ];
        } ''
          mkdir -p $out/share/fonts/X11/misc
          # Copy all font files
          cp ${pkgs.font-misc-misc}/share/fonts/X11/misc/*.pcf.gz $out/share/fonts/X11/misc/
          # Copy font aliases
          cp ${pkgs.font-alias}/share/fonts/X11/misc/fonts.alias $out/share/fonts/X11/misc/
          # Regenerate fonts.dir with mkfontdir
          cd $out/share/fonts/X11/misc
          ${pkgs.mkfontscale}/bin/mkfontdir
        '';

        # Wayland-safe font-path snippet (single line, no newlines: it is
        # interpolated mid-command after a trailing backslash).
        fontWrapSnippet = fontPath:
          "--run 'if [ -n \"\${DISPLAY:-}\" ]; then ${pkgs.xset}/bin/xset +fp ${fontPath} 2>/dev/null || true; ${pkgs.xset}/bin/xset fp rehash 2>/dev/null || true; fi'";

        xevil = pkgs.stdenv.mkDerivation rec {
          pname = "xevil";
          version = "2.02r-unstable-2023-10-28";

          src = pkgs.fetchFromGitHub {
            owner = "lvella";
            repo = "xevil";
            rev = "9ca85059d5195be0eb15e107de3bb9d1b49e5f99";
            hash = "sha256-LOYsIBIOX0rOY97uU61HXM4wro92f6DDtVoJShOvGpI=";
          };

          nativeBuildInputs = [
            pkgs.pkg-config
            pkgs.makeWrapper
            pkgs.imagemagick
            pkgs.copyDesktopItems
          ];

          desktopItems = [
            (pkgs.makeDesktopItem {
              name = "xevil";
              exec = "xevil";
              icon = "xevil";
              desktopName = "XEvil";
              comment = "A side-view, fast-action, kill-everything game";
              categories = [ "Game" "ActionGame" ];
              keywords = [ "game" "action" "multiplayer" ];
            })
          ];

          buildInputs = [
            pkgs.libx11
            pkgs.libxpm
          ];

          # The game requires the 9x15 bitmap font at runtime
          propagatedBuildInputs = [
            pkgs.font-misc-misc
          ];

          makeFlags = [
            "CC=${pkgs.stdenv.cc.targetPrefix}cc"
            "CXX=${pkgs.stdenv.cc.targetPrefix}c++"
          ];

          # No configure script, just make
          dontConfigure = true;

          # Fix hardcoded /bin/uname and /usr/bin/uname paths
          postPatch = ''
            substituteInPlace cmn/utils.cpp \
              --replace-fail '"/bin/uname"' '"${pkgs.coreutils}/bin/uname"' \
              --replace-fail '"/usr/bin/uname"' '"${pkgs.coreutils}/bin/uname"'
          '';

          installPhase = ''
            runHook preInstall

            mkdir -p $out/bin
            install -Dm755 x11/REDHAT_LINUX/xevil $out/bin/.xevil-unwrapped
            install -Dm755 x11/REDHAT_LINUX/serverping $out/bin/xevil-serverping

            mkdir -p $out/share/doc/xevil
            cp -r instructions/* $out/share/doc/xevil/
            install -Dm644 compiling.html $out/share/doc/xevil/
            install -Dm644 readme.txt $out/share/doc/xevil/

            # Convert XPM icon to PNG and install at various sizes
            for size in 16 32 48 64 128; do
              mkdir -p $out/share/icons/hicolor/''${size}x''${size}/apps
              convert x11/bitmaps/ui/xevil_icon.xpm -resize ''${size}x''${size} \
                $out/share/icons/hicolor/''${size}x''${size}/apps/xevil.png
            done

            runHook postInstall
          '';

          # Wrap the binary to ensure the font path is set (Wayland-safe:
          # no-op without DISPLAY, never fails under XWayland/headless).
          postFixup = let
            fontPath = "${xevilFonts}/share/fonts/X11/misc";
          in ''
            makeWrapper $out/bin/.xevil-unwrapped $out/bin/xevil \
              ${fontWrapSnippet fontPath} \
              --prefix PATH : "${pkgs.coreutils}/bin"
          '';

          meta = with pkgs.lib; {
            description = "A side-view, single or network-multiplayer, fast-action, kill-everything game";
            homepage = "https://www.xevil.com/";
            license = licenses.gpl2Only;
            maintainers = [ ];
            platforms = platforms.linux;
            mainProgram = "xevil";
          };
        };

        # OPL3 (YMF262) emulator for MIDI music (libADLMIDI).
        # Not in nixpkgs; built from upstream release.
        libadlmidi = pkgs.stdenv.mkDerivation rec {
          pname = "libADLMIDI";
          version = "1.6.2.1";

          src = pkgs.fetchFromGitHub {
            owner = "Wohlstand";
            repo = "libADLMIDI";
            rev = "99c5e03a5cf9b4fdf35b53efddb853c96320d50f";
            hash = "sha256-jymcfwgxBIWizrOyesl+ujIRaSq/yxkCFykWTt0EooM=";
          };

          nativeBuildInputs = [ pkgs.cmake ];

          cmakeFlags = [
            "-DlibADLMIDI_SHARED=ON"
            "-DlibADLMIDI_STATIC=OFF"
          ];

          # Upstream .pc joins prefix with an absolute libdir, producing
          # a bogus doubled path (${exec_prefix}//nix/store/...). Collapse
          # then strip the prefix so both dirs are plain absolute paths.
          postInstall = ''
            substituteInPlace $out/lib/pkgconfig/libADLMIDI.pc \
              --replace '//nix' '/nix' \
              --replace-fail 'libdir=''${exec_prefix}/nix' 'libdir=/nix' \
              --replace-fail 'includedir=''${prefix}/nix' 'includedir=/nix'
          '';

          meta = with pkgs.lib; {
            description = "Software MIDI synthesizer with OPL3 emulation";
            homepage = "https://github.com/Wohlstand/libADLMIDI";
            license = licenses.gpl3Plus;
            platforms = platforms.linux;
          };
        };

        # Modernized fork: benwbooth/xevil modern-qt branch.
        # Wired: SDL3 SFX + OPL3-emulated MIDI music + SDL3 gamepad.
        # Qt6 viewport port is scaffolded in qt/ (phase 3); Qt6 is in
        # devShell for next step.
        xevil-sdl = pkgs.stdenv.mkDerivation rec {
          pname = "xevil-sdl";
          version = "2.02r-modern-qt-2026-11-29";

          src = pkgs.fetchFromGitHub {
            owner = "benwbooth";
            repo = "xevil";
            rev = "3e0f7dcacf7581a6f4cee6ecedaef3d2eecbd0d1b";
            hash = "sha256-JrLjNv08lS5O9Jr1h0vQVekUMnKXY7UAwVAj63hfhZo=";
          };

          nativeBuildInputs = [
            pkgs.cmake
            pkgs.pkg-config
            pkgs.makeWrapper
            pkgs.imagemagick
            pkgs.copyDesktopItems
          ];

          buildInputs = [
            pkgs.libx11
            pkgs.libxpm
            pkgs.sdl3
            libadlmidi
          ];

          propagatedBuildInputs = [
            pkgs.font-misc-misc
          ];

          desktopItems = [
            (pkgs.makeDesktopItem {
              name = "xevil-sdl";
              exec = "xevil-sdl";
              icon = "xevil";
              desktopName = "XEvil (SDL audio/gamepad)";
              comment = "XEvil with SDL3 SFX, OPL3 MIDI music + gamepad (modern-qt)";
              categories = [ "Game" "ActionGame" ];
              keywords = [ "game" "action" "multiplayer" ];
            })
          ];

          cmakeFlags = [
            "-DXEVIL_SDL_AUDIO=ON"
            "-DXEVIL_GAMEPAD=ON"
            "-DXEVIL_OPL3=ON"
          ];

          # Installed by CMake: bin/xevil, bin/xevil-serverping,
          # share/xevil/assets/{sounds,music}. Rename bin/xevil -> xevil-sdl
          # wrapper below; keep serverping name with -sdl suffix.
          postInstall = ''
            mkdir -p $out/share/doc/xevil-sdl
            cp -r ${src}/instructions $out/share/doc/xevil-sdl/ 2>/dev/null || true
            cp ${src}/assets/SOUNDMAP.md $out/share/doc/xevil-sdl/ 2>/dev/null || true
            cp ${src}/docs/MODERNIZATION.md $out/share/doc/xevil-sdl/ 2>/dev/null || true
            cp ${src}/compiling.html $out/share/doc/xevil-sdl/ 2>/dev/null || true
            cp ${src}/readme.txt $out/share/doc/xevil-sdl/ 2>/dev/null || true
            for size in 16 32 48 64 128; do
              mkdir -p $out/share/icons/hicolor/''${size}x''${size}/apps
              convert ${src}/x11/bitmaps/ui/xevil_icon.xpm -resize ''${size}x''${size} \
                $out/share/icons/hicolor/''${size}x''${size}/apps/xevil.png
            done
            mv $out/bin/xevil $out/bin/.xevil-sdl-unwrapped
            mv $out/bin/xevil-serverping $out/bin/xevil-sdl-serverping
          '';

          postFixup = let
            fontPath = "${xevilFonts}/share/fonts/X11/misc";
          in ''
            makeWrapper $out/bin/.xevil-sdl-unwrapped $out/bin/xevil-sdl \
              ${fontWrapSnippet fontPath} \
              --set XEVIL_ASSETS "$out/share/xevil/assets" \
              --prefix PATH : "${pkgs.coreutils}/bin" \
              --prefix SDL_GAMECONTROLLERCONFIG : "" \
              --suffix LD_LIBRARY_PATH : "${pkgs.lib.makeLibraryPath [ pkgs.sdl3 ]}"
          '';

          meta = with pkgs.lib; {
            description = "XEvil with SDL3 SFX, OPL3-emulated MIDI music + gamepad (X11, modern-qt foundation)";
            homepage = "https://github.com/benwbooth/xevil";
            # Combined work links GPLv3+ OPL3 synth code (xevil itself
            # is GPL-2.0-or-later per its headers).
            license = licenses.gpl3Plus;
            maintainers = [ ];
            platforms = platforms.linux;
            mainProgram = "xevil-sdl";
          };
        };

        # Qt6 frontend: same game, native Wayland (no Xlib in our code).
        xevil-qt = pkgs.stdenv.mkDerivation rec {
          pname = "xevil-qt";
          version = "2.02r-modern-qt-2026-11-30";

          src = pkgs.fetchFromGitHub {
            owner = "benwbooth";
            repo = "xevil";
            rev = "3e0f7dcacf7581a6f4cee6ecedaef3d2eecbd0d1b";
            hash = "sha256-JrLjNv08lS5O9Jr1h0vQVekUMnKXY7UAwVAj63hfhZo=";
          };

          nativeBuildInputs = [
            pkgs.cmake
            pkgs.pkg-config
            pkgs.imagemagick
            pkgs.copyDesktopItems
            pkgs.qt6.wrapQtAppsHook
          ];

          buildInputs = [
            pkgs.qt6.qtbase
            pkgs.qt6.qtwayland
            pkgs.sdl3
            libadlmidi
          ];

          desktopItems = [
            (pkgs.makeDesktopItem {
              name = "xevil-qt";
              exec = "xevil-qt";
              icon = "xevil";
              desktopName = "XEvil (Qt, Wayland-native)";
              comment = "XEvil with Qt6 UI, OPL3 MIDI music + gamepad";
              categories = [ "Game" "ActionGame" ];
              keywords = [ "game" "action" "multiplayer" ];
            })
          ];

          cmakeFlags = [
            "-DXEVIL_QT=ON"
            "-DXEVIL_SDL_AUDIO=ON"
            "-DXEVIL_GAMEPAD=ON"
            "-DXEVIL_OPL3=ON"
          ];

          # Installed by CMake: bin/xevil, bin/xevil-serverping,
          # share/xevil/assets/{sounds,music}. Rename to xevil-qt before
          # wrapQtAppsHook wraps the final binary in fixupPhase.
          postInstall = ''
            mkdir -p $out/share/doc/xevil-qt
            cp -r ${src}/instructions $out/share/doc/xevil-qt/ 2>/dev/null || true
            cp ${src}/assets/SOUNDMAP.md $out/share/doc/xevil-qt/ 2>/dev/null || true
            cp ${src}/docs/MODERNIZATION.md $out/share/doc/xevil-qt/ 2>/dev/null || true
            cp ${src}/compiling.html $out/share/doc/xevil-qt/ 2>/dev/null || true
            cp ${src}/readme.txt $out/share/doc/xevil-qt/ 2>/dev/null || true
            for size in 16 32 48 64 128; do
              mkdir -p $out/share/icons/hicolor/''${size}x''${size}/apps
              convert ${src}/x11/bitmaps/ui/xevil_icon.xpm -resize ''${size}x''${size} \
                $out/share/icons/hicolor/''${size}x''${size}/apps/xevil.png
            done
            mv $out/bin/xevil $out/bin/xevil-qt
            mv $out/bin/xevil-serverping $out/bin/xevil-qt-serverping
          '';

          # wrapQtAppsHook sets the Qt plugin paths; add assets dir and
          # prefer the Wayland platform when a compositor is present
          # (falls back to X11/XWayland otherwise).
          qtWrapperArgs = [
            "--set" "XEVIL_ASSETS" "${placeholder "out"}/share/xevil/assets"
          ];

          meta = with pkgs.lib; {
            description = "XEvil with Qt6 UI (Wayland-native), OPL3 MIDI music + gamepad";
            homepage = "https://github.com/benwbooth/xevil";
            # Combined work links GPLv3+ OPL3 synth code (xevil itself
            # is GPL-2.0-or-later per its headers).
            license = licenses.gpl3Plus;
            maintainers = [ ];
            platforms = platforms.linux;
            mainProgram = "xevil-qt";
          };
        };

      in {
        packages = {
          default = xevil;
          xevil = xevil;
          xevil-sdl = xevil-sdl;
          xevil-qt = xevil-qt;
        };

        apps.default = {
          type = "app";
          program = "${xevil}/bin/xevil";
        };

        apps.xevil-qt = {
          type = "app";
          program = "${xevil-qt}/bin/xevil-qt";
        };

        apps.xevil-sdl = {
          type = "app";
          program = "${xevil-sdl}/bin/xevil-sdl";
        };

        devShells.default = pkgs.mkShell {
          FLAKE_INPUTS = builtins.concatStringsSep ":" (
            map (input: input.outPath) (
              builtins.attrValues (builtins.removeAttrs inputs [ "self" ])
            )
          );

          inputsFrom = [ xevil xevil-sdl ];
          packages = with pkgs; [
            cmake
            pkg-config
            sdl3
            libadlmidi
            qt6.qtbase
            qt6.qtmultimedia
            qt6.wrapQtAppsHook
          ];
        };
      }
    );
}
