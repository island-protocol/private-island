// The build tasks pass ISLAND_APP_NAME as a --dart-define.
// ignore: do_not_use_environment
const appName = String.fromEnvironment(
  "ISLAND_APP_NAME",
  defaultValue: "island",
);
