{
  lib,
  rustPlatform,
  systemd,
  libsecret,
  pinentry-qt,
  pinentry-curses,
  dbus,
  gnome-keyring,
  python3,
}:

rustPlatform.buildRustPackage {
  pname = "pinentry-gaze";
  version = "0.1.0";

  src = ./.;
  cargoLock.lockFile = ./Cargo.lock;

  nativeBuildInputs = [ python3 ];
  buildInputs = [ dbus ];

  # Baked into the binaries by option_env!. Runtime PINENTRY_GAZE_* overrides
  # still win, which is how the protocol test injects its mocks.
  env = {
    PINENTRY_GAZE_BUSCTL = "${systemd}/bin/busctl";
    PINENTRY_GAZE_SECRET_TOOL = "${libsecret}/bin/secret-tool";
    PINENTRY_GAZE_QT = "${pinentry-qt}/bin/pinentry-qt";
    PINENTRY_GAZE_CURSES = "${pinentry-curses}/bin/pinentry-curses";
    PINENTRY_GAZE_DBUS_DAEMON = "${dbus}/bin/dbus-daemon";
    PINENTRY_GAZE_GNOME_KEYRING = "${gnome-keyring}/bin/gnome-keyring-daemon";
  };

  checkPhase = ''
    runHook preCheck
    cargo test --offline --release
    pinentry=$(find "$PWD/target" -type f -path '*/release/pinentry' ! -path '*/deps/*' | head -n 1)
    test -n "$pinentry"
    ${python3}/bin/python3 ${./tests/test_protocol.py} "$pinentry"
    runHook postCheck
  '';

  postInstall = ''
    mkdir -p $out/libexec $out/lib/systemd/system
    mv $out/bin/pinentry-gaze-compare $out/libexec/pinentry-gaze-compare
    mv $out/bin/pinentry-gaze-secrets $out/libexec/pinentry-gaze-secrets
    sed "s|@compare@|$out/libexec/pinentry-gaze-compare|g" \
      pinentry-gaze@.service > $out/lib/systemd/system/pinentry-gaze@.service
    sed "s|@secrets@|$out/libexec/pinentry-gaze-secrets|g" \
      pinentry-gaze-secrets.service > $out/lib/systemd/system/pinentry-gaze-secrets.service
    cp pinentry-gaze.socket $out/lib/systemd/system/pinentry-gaze.socket
  '';

  meta = {
    description = "Pinentry that unlocks an enrolled GPG keygrip with Gaze and org.freedesktop.secrets";
    mainProgram = "pinentry";
    platforms = lib.platforms.linux;
  };
}
