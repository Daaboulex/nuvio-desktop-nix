{
  lib,
  stdenv,
  callPackage,
  fetchFromGitHub,
  fetchurl,
  runCommand,
  dpkg,
  gradle_9,
  jdk17_headless,
  jdk25,
  jre25_minimal,
  autoPatchelfHook,
  cmake,
  imagemagick,
  makeBinaryWrapper,
  pkg-config,
  wrapGAppsHook3,
  fontconfig,
  glib,
  glib-networking,
  gst_all_1,
  gtk3,
  libGL,
  libgbm,
  libx11,
  libxcomposite,
  libxext,
  libxrandr,
  mpv-unwrapped,
  shared-mime-info,
  webkitgtk_4_1,
  SDL2,
  xdg-utils,
}:
let
  gradle = gradle_9;
  jre = jre25_minimal.override {
    modules = [
      "java.base"
      "java.datatransfer"
      "java.desktop"
      "java.instrument"
      "java.logging"
      "java.management"
      "java.net.http"
      "java.prefs"
      "java.xml"
      "jdk.accessibility"
      "jdk.httpserver"
      "jdk.management"
      "jdk.net"
      "jdk.security.auth"
      "jdk.unsupported"
    ];
  };
  slf4j-simple = fetchurl {
    url = "mirror://maven/org/slf4j/slf4j-simple/2.0.17/slf4j-simple-2.0.17.jar";
    hash = "sha256-3f6lmsB0xtPiSsLDhiLS2WOJXhf3CzjtS9rk14C+aWQ=";
  };
  usenetEngine = callPackage ./usenet-engine.nix { };
  desktopId = "com.nuvio.media.desktop";
  version = "0.1.45-beta";
  release = fetchurl {
    url = "https://github.com/NuvioMedia/NuvioDesktop/releases/download/${version}/Nuvio-Linux-x86_64-${version}.deb";
    hash = "sha256-P45sCII6v7EpXZ0F6siwS6gW6KDOqD3bTsC8Ujt/zj8=";
  };
  buildConstants =
    runCommand "nuvio-build-constants-${version}"
      {
        nativeBuildInputs = [
          dpkg
          jdk25
        ];
        configClasses = [
          "core.network.SupabaseConfig:NUVIO_SUPABASE_"
          "features.trakt.TraktConfig:TRAKT_"
          "features.simkl.SimklConfig:SIMKL_"
          "features.tmdb.TmdbConfig:TMDB_"
          "features.mdblist.MdbListConfig:MDBLIST_"
          "features.discordrpc.DiscordConfig:NUVIO_DISCORD_"
          "features.player.skip.IntroDbConfig:INTRODB_API_"
          "features.details.ImdbEpisodeRatingsConfig"
          "features.debrid.PremiumizeConfig:PREMIUMIZE_"
          "features.settings.CommunityConfig"
        ];
      }
      ''
        dpkg-deb --fsys-tarfile ${release} > release.tar
        tar -xOf release.tar --wildcards '*/composeApp-desktop-*.jar' > app.jar
        for entry in $configClasses; do
          IFS=: read -r class prefix <<< "$entry"
          javap -constants -cp app.jar "com.nuvio.app.$class" > constants.txt
          sed -nE "s/.* java\\.lang\\.String (\\w+) = \"(.*)\";$/$prefix\\1=\\2/p" constants.txt >> "$out"
        done
        if ! grep -q '^NUVIO_SUPABASE_URL=.' "$out"; then
          echo "the release holds no backend address where this build reads it"
          exit 1
        fi
      '';
in
stdenv.mkDerivation (finalAttrs: {
  pname = "nuvio-desktop";
  inherit version;

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "NuvioMedia";
    repo = "NuvioDesktop";
    tag = finalAttrs.version;
    postFetch = "rm -r $out/composeApp/src/desktopMain/native/{macos,windows}";
    hash = "sha256-N4rPpARKB/J/IJ7djHpZd3SMDSFQYBf9Bqeqo8d8b3A=";
  };

  postPatch = ''
    substituteInPlace composeApp/src/desktopMain/kotlin/com/nuvio/app/core/build/AppFeaturePolicy.desktop.kt \
      --replace-fail 'inAppUpdaterEnabled: Boolean = true' 'inAppUpdaterEnabled: Boolean = false' \
      --replace-fail 'p2pEnabled: Boolean = true' 'p2pEnabled: Boolean = false'

    cp --no-preserve=mode ${./HostOnlyLinksStream.kt} composeApp/src/desktopMain/kotlin/com/nuvio/app/HostOnlyLinksStream.kt
    substituteInPlace composeApp/src/desktopMain/kotlin/com/nuvio/app/Main.kt \
      --replace-fail 'fun main(args: Array<String>) {' 'fun main(args: Array<String>) {
    System.setOut(HostOnlyLinksStream(System.out))
    System.setErr(HostOnlyLinksStream(System.err))' \
      --replace-fail '    installDesktopOpenUriHandler()' '    java.awt.Toolkit.getDefaultToolkit().javaClass.getDeclaredField("awtAppClassName").apply { isAccessible = true }.set(null, "${desktopId}")
    installDesktopOpenUriHandler()'

    substituteInPlace composeApp/src/desktopMain/kotlin/com/nuvio/app/features/player/LinuxMprisPlayer.kt \
      --replace-fail 'DESKTOP_ENTRY = "nuvio"' 'DESKTOP_ENTRY = "${desktopId}"'

    substituteInPlace scripts/linux/linux-shortcut-definition.sh \
      --replace-fail 'STARTUP_WM_CLASS="com-nuvio-app-MainKt"' 'STARTUP_WM_CLASS="${desktopId}"'

    substituteInPlace composeApp/build.gradle.kts \
      --replace-fail 'isLinuxHost && isX64Host -> "linux-x64"' 'isLinuxHost && isX64Host -> null'

    substituteInPlace composeApp/src/desktopMain/kotlin/com/nuvio/app/features/usenet/UsenetEngineHost.desktop.kt \
      --replace-fail 'DesktopHostOs.WINDOWS, DesktopHostOs.LINUX -> x64' 'DesktopHostOs.LINUX -> true
            DesktopHostOs.WINDOWS -> x64'

    substituteInPlace settings.gradle.kts \
      --replace-fail 'include(":androidApp")' "" \
      --replace-fail 'include(":baselineprofile")' ""

    rm -r composeApp/src/desktopMain/native/linux/engine

    cp --no-preserve=mode ${buildConstants} local.properties
  '';

  nativeBuildInputs = [
    gradle
    autoPatchelfHook
    cmake
    imagemagick
    makeBinaryWrapper
    pkg-config
    wrapGAppsHook3
  ];
  dontUseCmakeConfigure = true;

  buildInputs = [
    fontconfig
    glib-networking
    gst_all_1.gstreamer
    gst_all_1.gst-plugins-base
    gst_all_1.gst-plugins-good
    gst_all_1.gst-libav
    gtk3
    libGL
    libgbm
    libx11
    libxcomposite
    libxext
    mpv-unwrapped
    webkitgtk_4_1
    stdenv.cc.cc.lib
  ];
  # why: Skiko opens libXrandr by name to read the monitor's refresh rate, and draws at 60 Hz without it
  appendRunpaths = [ "${lib.getLib libxrandr}/lib" ];

  env.JAVA_HOME = gradle.jdk.home;

  mitmCache = gradle.fetchDeps {
    pkg = finalAttrs.finalPackage;
    data = ./deps.json;
  };

  gradleBuildTask = ":composeApp:createReleaseDistributable";
  gradleUpdateTask = "${finalAttrs.gradleBuildTask} -x :composeMediaPlayer:buildNativeLinux";
  preGradleUpdate = ''
    export ANDROID_USER_HOME="$(mktemp -d)"
  '';
  postGradleUpdate = ''
    gradle -Dos.arch=${if stdenv.hostPlatform.isx86_64 then "aarch64" else "amd64"} \
      :composeApp:dependencies --configuration desktopRuntimeClasspath >/dev/null
  '';
  gradleFlags = [
    "-Dfile.encoding=utf-8"
    "--no-configuration-cache"
    "-Pkotlin.native.ignoreDisabledTargets=true"
    "-Pkotlin.native.enableKlibsCrossCompilation=false"
    "-Porg.gradle.java.installations.auto-download=false"
    "-Porg.gradle.java.installations.auto-detect=false"
    "-Porg.gradle.java.installations.paths=${jdk25.home},${jdk17_headless.home}"
  ];

  dontWrapGApps = true;

  installPhase = ''
    runHook preInstall

    mkdir -p $out/{lib,share/{applications,metainfo}}

    cp -r composeApp/build/compose/binaries/main-release/app/Nuvio/lib/app $out/lib/

    install -Dm644 ${slf4j-simple} $out/lib/app/slf4j-simple.jar

    install -Dm644 scripts/linux/${desktopId}.metainfo.xml $out/share/metainfo/${desktopId}.metainfo.xml

    source scripts/linux/linux-shortcut-definition.sh
    nuvio_linux_write_desktop_entry_file \
      "$out/share/applications/${desktopId}.desktop" \
      "nuvio %u" \
      "${desktopId}"

    for size in 48 64 128 256 512; do
      mkdir -p $out/share/icons/hicolor/''${size}x''${size}/apps
      magick composeApp/src/desktopMain/resources/icons/nuvio-app-icon-transparent.png \
        -resize ''${size}x''${size} \
        $out/share/icons/hicolor/''${size}x''${size}/apps/${desktopId}.png
    done

    makeBinaryWrapper ${jre}/bin/java $out/bin/nuvio \
      --inherit-argv0 \
      --set _JAVA_AWT_WM_NONREPARENTING 1 \
      --set JAVA_HOME ${jre.home} \
      --suffix PATH : ${
        lib.makeBinPath [
          glib
          xdg-utils
        ]
      } \
      "''${gappsWrapperArgs[@]}" \
      --prefix XDG_DATA_DIRS : ${shared-mime-info}/share \
      --add-flags "-Djava.library.path=${lib.makeLibraryPath finalAttrs.buildInputs}" \
      --add-flags "-Djpackage.app-version=${finalAttrs.version}" \
      --add-flags "-Dcompose.application.resources.dir=$out/lib/app/resources" \
      --add-flags "-Dcompose.application.configure.swing.globals=true" \
      --add-flags "-Dskiko.library.path=$out/lib/app" \
      --add-flags "-Djna.library.path=${
        lib.makeLibraryPath [
          SDL2
          glib
        ]
      }" \
      --add-flags "-Dnuvio.usenet.engine=${lib.getExe usenetEngine}" \
      --add-flags "-Djdk.gtk.version=0" \
      --add-flags "--add-opens=java.desktop/java.awt=ALL-UNNAMED" \
      --add-flags "--add-opens=java.desktop/java.awt.event=ALL-UNNAMED" \
      --add-flags "--add-opens=java.desktop/sun.awt.X11=ALL-UNNAMED" \
      --add-flags "--enable-native-access=ALL-UNNAMED" \
      --add-flags "-Xms256m" \
      --add-flags "-Xmx2g" \
      --add-flags "-XX:MinHeapFreeRatio=15" \
      --add-flags "-XX:MaxHeapFreeRatio=50" \
      --add-flags "-XX:G1PeriodicGCInterval=15000" \
      --add-flags "-XX:+ExplicitGCInvokesConcurrent" \
      --add-flag "-cp" \
      --add-flag "$out/lib/app/*" \
      --add-flag "com.nuvio.app.MainKt"

    runHook postInstall
  '';

  passthru = { inherit buildConstants usenetEngine; };

  meta = {
    description = "Open-source media app that turns your own sources into a library";
    homepage = "https://nuvio.tv";
    downloadPage = "https://github.com/NuvioMedia/NuvioDesktop/releases";
    changelog = "https://github.com/NuvioMedia/NuvioDesktop/releases/tag/${finalAttrs.version}";
    license = lib.licenses.gpl3Only;
    mainProgram = "nuvio";
    sourceProvenance = with lib.sourceTypes; [
      fromSource
      binaryBytecode
      binaryNativeCode
    ];
    platforms = [
      "aarch64-linux"
      "x86_64-linux"
    ];
  };
})
