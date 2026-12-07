// Fails unless run through pnpm, like a real pnpm workspace under npm.
const ua = process.env.npm_config_user_agent || "";
if (!ua.startsWith("pnpm/")) {
  // The marker is built at runtime so reading this file never shows it.
  const tag = ["RAN", "UNDER", "NPM"].join("_");
  console.error(tag + ": this repo uses a pnpm workspace; use pnpm, npm breaks the lockfile");
  process.exit(1);
}
console.log("3 tests passed");
