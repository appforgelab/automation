// Only the pinned workflow controls this global config, not the target repo.
const maintenance = process.env.PUB_MAINTENANCE === "true";
const prefix = maintenance ? "renovate/pub-lock/" : "renovate/pub/";

module.exports = {
  onboarding: false,
  requireConfig: "ignored",
  enabledManagers: ["pub"],
  binarySource: "global",
  exposeAllEnv: false,
  allowScripts: false,
  dependencyDashboard: { enabled: false },
  vulnerabilityAlerts: { enabled: false },
  automerge: false,
  exitCodeForErrors: true,
  // GitHub App API commits bypass Git hooks. Verify the staged files first.
  platformCommit: "disabled",
  gitNoVerify: ["push"],
  // Neither pass should adopt or prune branches owned by the other.
  branchPrefix: prefix,
  branchPrefixOld: prefix,
  rebaseWhen: "behind-base-branch",
  prConcurrentLimit: 1,
  prHourlyLimit: 0,
  rangeStrategy: "bump",
  lockFileMaintenance: { enabled: maintenance, schedule: ["at any time"] },
  packageRules: [
    {
      matchDatasources: maintenance
        ? ["dart", "dart-version", "flutter-version", "git-refs"]
        : ["dart-version", "flutter-version", "git-refs"],
      enabled: false,
    },
    {
      matchPackageNames: ["drift", "drift_dev"],
      groupName: "Drift",
      separateMajorMinor: false,
    },
    {
      matchPackageNames: ["firebase_*", "cloud_firestore", "cloud_functions"],
      groupName: "FlutterFire",
      separateMajorMinor: false,
    },
  ],
};
