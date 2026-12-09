/// Switches that are decided when the app is built, not at run time.
///
/// The video diagnosis is a build for one job: standing in front of the screen
/// and reading what the player says. It is off in every normal build, and the
/// panel is not built at all then. The diagnostic build is the same code with
/// `--dart-define=VIDEO_DIAG=true`.
const bool kVideoDiagnostic = bool.fromEnvironment('VIDEO_DIAG');
