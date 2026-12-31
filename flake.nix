{
  description = "nixarchy.podman -- Podman in the Omarchy shell: a bar widget and a full-screen keyboard menu";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = nixpkgs.lib.genAttrs systems;

      manifest = builtins.fromJSON (builtins.readFile ./manifest.json);

      # Exactly what the shell loads. The artifacts, tests and README are for
      # whoever reads the repository, not for the plugin folder.
      files = [
        ./manifest.json
        ./LICENSE
        ./Model.js
        ./Panel.qml
        ./Menu.qml
        ./PodmanState.qml
        ./qmldir
        ./PodmanView.qml
        ./ResourceList.qml
        ./TabStrip.qml
        ./ShortcutSheet.qml
      ];

      pluginFor = pkgs:
        # runCommand and plain copies, deliberately: omarchy-plugin-validate
        # refuses any symlink inside a plugin folder, so symlinkJoin or a
        # linkFarm would fail validation at rebuild time.
        pkgs.runCommand "nixarchy-podman-${manifest.version}"
          {
            meta = with pkgs.lib; {
              description = "Omarchy plugin: Podman containers, images, volumes and networks on the bar and on a key";
              homepage = "https://github.com/olafkfreund/nixarchy-podman";
              license = licenses.mit;
              platforms = platforms.linux;
            };
          }
          ''
            mkdir -p "$out"
            ${nixpkgs.lib.concatMapStringsSep "\n" (f: ''cp ${f} "$out/${baseNameOf f}"'') files}
          '';
    in
    {
      packages = forAll (system:
        let pkgs = nixpkgs.legacyPackages.${system};
        in rec {
          default = nixarchy-podman;
          nixarchy-podman = pluginFor pkgs;
        });

      checks = forAll (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          plugin = self.packages.${system}.default;
        in
        {
          default = pkgs.runCommand "nixarchy-podman-check"
            { nativeBuildInputs = [ pkgs.nodejs pkgs.jq ]; }
            ''
              # Model.js carries all the logic, and runs under plain Node.
              cp -r ${./tests} tests
              cp ${./Model.js} Model.js
              node tests/run.js

              # The manifest is what the shell validates at load: a typo in it
              # is a plugin that silently never appears.
              jq -e '
                .schemaVersion == 1
                and .id == "nixarchy.podman"
                and (.kinds | index("menu") and index("bar-widget"))
                and .entryPoints.menu == "Menu.qml"
                and .entryPoints.barWidget == "Panel.qml"
                and (has("keepLoaded") | not)
              ' ${plugin}/manifest.json > /dev/null || {
                echo "manifest.json: schemaVersion, id, kinds, entryPoints is wrong, or keepLoaded is back" >&2
                exit 1
              }
              for f in $(jq -r '.entryPoints[]' ${plugin}/manifest.json); do
                test -f "${plugin}/$f" || { echo "entry point $f missing from the package" >&2; exit 1; }
              done

              # omarchy-plugin-validate refuses symlinks inside a plugin.
              if [ -n "$(find ${plugin} -mindepth 1 -type l)" ]; then
                echo "symlink inside the package" >&2; exit 1
              fi

              # ...but the package is built by copying, so it can never hold one.
              # `omarchy plugin add` clones this repo AS the plugin folder, so the
              # source is what the rule is actually about. Scoped to named paths:
              # the flake's source view includes .git (#24).
              if [ -n "$(find ${./docs} ${./share} ${./tests} -type l)" ] \
                 || [ -n "$(find ${./.} -maxdepth 1 -type l)" ]; then
                echo "symlink in the repository" >&2; exit 1
              fi

              # nixarchy's own plugin validation fails the rebuild on these. Code,
              # configuration and scripts, comments included -- naming the rule in
              # AGENTS.md or the README is not a violation (#24).
              if grep -nwE 'pacman|yay' ${./Model.js} ${./manifest.json} \
                   ${./docs}/capture.sh ${./share}/*.jsonc ${plugin}/*.qml; then
                echo "Arch package manager reference above" >&2; exit 1
              fi

              # A literal colour survives a theme switch and looks wrong. Model.js
              # carries all the logic and was never scanned (#24).
              if grep -nE '"#[0-9a-fA-F]{3,8}"' ${plugin}/*.qml ${./Model.js}; then
                echo "hardcoded colour above; use a Color.* token" >&2; exit 1
              fi

              # The menu is drawn larger by picking larger tokens, never by a
              # factor. A scale: transform magnifies after layout (wrap and
              # elide computed at the wrong size, content clipped unreachably);
              # a flat multiplier keeps this surface a fixed percentage above
              # every other one and overrides a pinned theme token (#30).
              if grep -nwE 'textScale|uiScale' ${plugin}/*.qml; then
                echo "a text multiplier is back; use the large roles instead" >&2
                exit 1
              fi
              # By name is not enough: a bare `scale: 1.45` with no named
              # property passes the grep above. Tested, and reported by the
              # nixarchy.devenv review that filed #30.
              if grep -nE '^[[:space:]]*scale:' ${plugin}/*.qml; then
                echo "a scale transform is back; it magnifies after layout" >&2
                exit 1
              fi

              # A binding to a property that does not exist is undefined, not an
              # error: 1.1.0 lost its tab counts to one (#47). Only this message
              # -- without the shell's own modules the rest of the lint is noise.
              ${pkgs.qt6.qtdeclarative}/bin/qmllint \
                -I ${pkgs.qt6.qtdeclarative}/${pkgs.qt6.qtbase.qtQmlPrefix} \
                ${plugin}/*.qml > lint 2>&1 || true
              if ! grep -q '\[unqualified\]\|\[import\]' lint; then
                echo "qmllint did not run:" >&2; cat lint >&2; exit 1
              fi
              if grep -E 'Member "[^"]+" not found on type' lint; then
                echo "a binding to a property that does not exist, above" >&2; exit 1
              fi

              # The pipefail rule, by the two invariants a grep can assert exactly:
              # every head-bounded pipeline carries pipefail, and nothing tests a
              # bare exit 0 -- a truncating head exits 141 (#21).
              pf=$(grep -c 'set -o pipefail' ${./PodmanState.qml})
              hd=$(grep -c 'head -c' ${./PodmanState.qml})
              test "$pf" -eq "$hd" || {
                echo "a head-bounded pipeline without pipefail, or the reverse" >&2
                exit 1
              }
              if grep -n 'code === 0' ${./PodmanState.qml}; then
                echo "use Model.commandSucceeded: a truncating head exits 141" >&2
                exit 1
              fi

              # The singleton is shared by both surfaces, so it holds data and
              # processes only: per-surface state (tab, close request) lives in
              # PodmanView, or one surface would drive the other.
              if grep -nE 'closeRequested|tabReset|property string tab\b' ${./PodmanState.qml}; then
                echo "per-surface state is back in PodmanState" >&2; exit 1
              fi

              touch "$out"
            '';
        });
    };
}
