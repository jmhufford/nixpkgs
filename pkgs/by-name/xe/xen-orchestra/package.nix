{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchYarnDeps,
  makeWrapper,
  nodejs,
  patchelf,
  yarnConfigHook,
  pkg-config,
  python3,
  buildPackages,
  srcOnly,
  gitMinimal,
  openssl,
  fuse,
  qemu-utils,
  nbdkit,
  libnbd,
  lvm2,
  cifs-utils,
  nfs-utils,
  util-linux,
  nixosTests,
  nix-update-script,
  callPackage,
  rustPlatform,
  aws-lc,
  cacert,
}:

let
  fuse2 = callPackage (import ./fuse-common.nix {
    version = "2.9.9";
    hash = "sha256-dgjM6M7xk5MHi9xPyCyvF0vq0KM8UCsEYBcMhkrdvfs=";
  }) { };
  src = fetchFromGitHub {
    owner = "vatesfr";
    repo = "xen-orchestra";
    rev = "1ac84b488c7cbcf29b41b8d6c8361b61705f3741";
    hash = "sha256-794GWLI9ocMRmosoho9SMFzor4RvI/iRz32mtddutrk=";
  };
  vectura = rustPlatform.buildRustPackage {
    pname = "xen-orchestra-vectura";
    version = "0.2.1";
    src = "${src}/@xen-orchestra/vmware-explorer/vectura";
    cargoLock.lockFile = "${src}/@xen-orchestra/vmware-explorer/vectura/Cargo.lock";
    nativeBuildInputs = [ pkg-config ];
    buildInputs = [ aws-lc ];
    preCheck = ''
      export SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt
    '';
    # Upstream tests the committed Linux binary; we build our own instead.
    checkFlags = [ "--skip=the_binary_at_the_crate_root_runs_as_this_version" ];
    meta.mainProgram = "vectura";
  };
in
stdenv.mkDerivation (finalAttrs: {
  pname = "xen-orchestra";
  version = "unstable-2026-11-16";

  inherit src;

  yarnOfflineCache = fetchYarnDeps {
    yarnLock = "${finalAttrs.src}/yarn.lock";
    hash = "sha256-W/CXlgoY11p9lGOyIy6rK0G66iiX9KktxOeNKTXuonI=";
  };

  nativeBuildInputs = [
    gitMinimal
    makeWrapper
    nodejs
    patchelf
    pkg-config
    python3
    python3.pkgs.distutils
    yarnConfigHook
  ];

  buildInputs = [
    fuse
    openssl
  ];

  runtimePath = lib.makeBinPath [
    cifs-utils
    fuse
    fuse2
    libnbd
    lvm2
    nbdkit
    nfs-utils
    openssl
    qemu-utils
    util-linux
  ];

  env = {
    npm_config_nodedir = "${srcOnly nodejs}";
    npm_config_node_gyp = "${buildPackages.nodejs}/lib/node_modules/npm/node_modules/node-gyp/bin/node-gyp.js";
    npm_config_update_notifier = "false";
  };

  dontYarnInstallDeps = true;

  postPatch = ''
    shortCommit=${lib.escapeShellArg (builtins.substring 0 8 finalAttrs.src.rev)}

    # The documentation has its own dependencies and is not installed.
    substituteInPlace package.json \
      --replace-fail ' && yarn build:doc' ""

    substituteInPlace packages/xo-server/.babelrc.cjs \
      --replace-fail "execFileSync('git', ['rev-parse', '--short', 'HEAD']).toString().trim()" "'$shortCommit'"

    substituteInPlace packages/xo-web/package.json \
      --replace-fail "GIT_HEAD=\$(git rev-parse HEAD) NODE_ENV=production gulp build" "GIT_HEAD=${finalAttrs.src.rev} NODE_ENV=production gulp build"

    substituteInPlace @xen-orchestra/web/package.json \
      --replace-fail \
        '"type-check": "vue-tsc --build --force"' \
        '"type-check": "${nodejs}/bin/node node_modules/vue-tsc/bin/vue-tsc.js --build --force"'
  '';

  configurePhase = ''
    runHook preConfigure

    export HOME="$TMPDIR/yarn-home"
    mkdir -p "$HOME"

    offlineCache="$TMPDIR/yarn-offline-cache"
    cp -R ${finalAttrs.yarnOfflineCache} "$offlineCache"
    chmod -R u+w "$offlineCache"

    diff yarn.lock "$offlineCache/yarn.lock"
    fixup-yarn-lock yarn.lock

    fuseTarball="$offlineCache/fuse_shared_library_linux___fuse_shared_library_linux_1.0.1.tgz"
    fuseSource="$TMPDIR/fuse-shared-library-linux"
    mkdir -p "$fuseSource"
    tar -xzf "$fuseTarball" -C "$fuseSource"
    chmod -R a-s "$fuseSource"
    tar -czf "$fuseTarball" -C "$fuseSource" package

    substituteInPlace yarn.lock \
      --replace-fail \
        'resolved fuse_shared_library_linux___fuse_shared_library_linux_1.0.1.tgz#fd182f0c5e8e46f5c9b0a7639a9db7d48b25c8d5' \
        'resolved "file:'"$offlineCache"'/fuse_shared_library_linux___fuse_shared_library_linux_1.0.1.tgz"'

    cat > .yarnrc <<EOF
    yarn-offline-mirror "$offlineCache"
    yarn-offline-mirror-pruning false
    EOF

    yarn install \
      --frozen-lockfile \
      --force \
      --production=false \
      --ignore-engines \
      --ignore-platform \
      --ignore-scripts \
      --no-progress \
      --non-interactive \
      --offline

    patchShebangs node_modules

    # In addition to building native addons, this creates executable links
    # missing from Yarn's workspace installation.
    npm --no-update-notifier rebuild --offline --build-from-source --verbose

    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild

    export NODE_ENV=production
    export TURBO_TELEMETRY_DISABLED=1
    yarn --offline run build

    # Drop build-time dependencies after the server and web interfaces have
    # been compiled, then rebuild the remaining native runtime addons.
    yarn install \
      --frozen-lockfile \
      --force \
      --production=true \
      --ignore-engines \
      --ignore-platform \
      --ignore-scripts \
      --no-progress \
      --non-interactive \
      --offline

    patchShebangs node_modules
    npm --no-update-notifier rebuild --offline --build-from-source --verbose

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    app=$out/libexec/xen-orchestra
    mkdir -p "$app" "$out/bin"

    cp -R . "$app"
    rm "$app/@xen-orchestra/vmware-explorer/vectura/vectura"
    ln -s ${lib.getExe vectura} "$app/@xen-orchestra/vmware-explorer/vectura/vectura"
    rm -rf \
      "$app/.git" \
      "$app/.github" \
      "$app/.husky" \
      "$app/.turbo" \
      "$app/docs"

    find "$app" -type f \
      \( -name '*.map' -o -name '*.o' -o -name '*.a' \) \
      -delete

    patchelf --add-rpath ${lib.makeLibraryPath [ fuse2 ]} \
      "$app/node_modules/fuse-native/build/Release/fuse.node"

    makeWrapper ${nodejs}/bin/node "$out/bin/xo-server" \
      --add-flags "$app/packages/xo-server/dist/cli.mjs" \
      --set-default NODE_ENV production \
      --prefix PATH : "$runtimePath" \
      --prefix PATH : /run/wrappers/bin

    makeWrapper ${nodejs}/bin/node "$out/bin/xo-server-db" \
      --add-flags "$app/packages/xo-server/dist/db-cli.mjs" \
      --set-default NODE_ENV production \
      --prefix PATH : "$runtimePath" \
      --prefix PATH : /run/wrappers/bin

    makeWrapper ${nodejs}/bin/node "$out/bin/xo-server-logs" \
      --add-flags "$app/packages/xo-server/dist/logs-cli.mjs" \
      --set-default NODE_ENV production \
      --prefix PATH : "$runtimePath" \
      --prefix PATH : /run/wrappers/bin

    makeWrapper ${nodejs}/bin/node "$out/bin/xo-server-recover-account" \
      --add-flags "$app/packages/xo-server/dist/recover-account-cli.mjs" \
      --set-default NODE_ENV production \
      --prefix PATH : "$runtimePath" \
      --prefix PATH : /run/wrappers/bin

    makeWrapper ${nodejs}/bin/node "$out/bin/xo-xcppool-ssh" \
      --add-flags "$app/packages/xo-server/dist/ssh-cli.mjs" \
      --set-default NODE_ENV production \
      --prefix PATH : "$runtimePath" \
      --prefix PATH : /run/wrappers/bin

    runHook postInstall
  '';

  passthru = {
    appDir = "${finalAttrs.finalPackage}/libexec/xen-orchestra";
    xoWebRoot = "${finalAttrs.finalPackage}/libexec/xen-orchestra/packages/xo-web/dist";
    xoWebNextRoot = "${finalAttrs.finalPackage}/libexec/xen-orchestra/@xen-orchestra/web/dist";
    inherit fuse2;
    tests = {
      inherit (nixosTests) xen-orchestra;
    };
    updateScript = nix-update-script { };
  };

  meta = {
    description = "Web UI and server for managing XCP-ng and XenServer infrastructure";
    homepage = "https://xen-orchestra.com/";
    changelog = "https://github.com/vatesfr/xen-orchestra/commits/master/";
    license = lib.licenses.agpl3Only;
    maintainers = with lib.maintainers; [ jrrom ];
    mainProgram = "xo-server";
    platforms = lib.platforms.linux;
  };
})
