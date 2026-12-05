/// Explicitly enabled only for private investigation builds.
const privateDiagnosticsEnabled = bool.fromEnvironment(
  'SONGBRIEF_PRIVATE_DIAGNOSTICS',
  defaultValue: false,
);
