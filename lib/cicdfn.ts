/**
 * ci-cd-functions: library shared by the TypeScript tasks (run by Deno).
 *
 * TypeScript port of lib/cicdfn.py (itself a port of lib/common.sh), with the
 * same conventions: logs on stderr with the [cicdfn] prefix, colors, GitHub
 * Actions annotations, exit codes and tool version checks.
 * Golden rule: tasks CHECK tools, they never INSTALL them.
 * Deno built-in APIs only (the tasks run with --no-remote --no-npm).
 */

// --- Exit codes --------------------------------------------------------------
export const EXIT_USAGE = 2; // invalid argument
export const EXIT_MISSING_TOOL = 3; // tool missing or too old

/** True for true/1/yes/on (case-insensitive). */
export function isTrue(value: string | undefined): boolean {
  return ["true", "1", "yes", "on"].includes((value ?? "").toLowerCase());
}

const env = (name: string): string | undefined => Deno.env.get(name);

// --- Colors ------------------------------------------------------------------
// Same decision order as lib/common.sh:
//   1. CICDFN_COLOR=always|never  (explicit choice wins)
//   2. NO_COLOR set               -> off
//   3. FORCE_COLOR set            -> on
//   4. auto: on if stderr is a terminal or CI=true
function colorEnabled(): boolean {
  const choice = env("CICDFN_COLOR") ?? "auto";
  if (choice === "always") return true;
  if (choice === "never") return false;
  if (env("NO_COLOR")) return false;
  if (env("FORCE_COLOR")) return true;
  return Deno.stderr.isTerminal() || isTrue(env("CI"));
}

const on = colorEnabled();
const RESET = on ? "\x1b[0m" : "";
const RED = on ? "\x1b[1;31m" : "";
const GREEN = on ? "\x1b[1;32m" : "";
const YELLOW = on ? "\x1b[1;33m" : "";
const BLUE = on ? "\x1b[1;34m" : "";

// --- Logging (always on stderr so task output stays clean) -------------------
function log(color: string, label: string, message: string): void {
  console.error(`${color}[cicdfn]${RESET} ${color}${label ? label + " " : ""}${message}${RESET}`);
}

const onGithub = (): boolean => env("GITHUB_ACTIONS") === "true";

export function logInfo(message: string): void {
  console.error(`${BLUE}[cicdfn]${RESET} ${message}`);
}

export function logSuccess(message: string): void {
  log(GREEN, "OK", message);
}

export function logWarn(message: string): void {
  if (onGithub()) console.error(`::warning::${message}`);
  else log(YELLOW, "WARN", message);
}

export function logError(message: string): void {
  if (onGithub()) console.error(`::error::${message}`);
  else log(RED, "ERROR", message);
}

export function die(code: number, message: string): never {
  logError(message);
  Deno.exit(code);
}

// --- Commands ----------------------------------------------------------------
export interface Output {
  code: number;
  stdout: string;
  stderr: string;
}

/** Runs a command and captures its output. A missing command gives code 127. */
export function capture(cmd: string, ...args: string[]): Output {
  try {
    const out = new Deno.Command(cmd, { args, stdout: "piped", stderr: "piped" }).outputSync();
    const text = new TextDecoder();
    return { code: out.code, stdout: text.decode(out.stdout), stderr: text.decode(out.stderr) };
  } catch (err) {
    if (err instanceof Deno.errors.NotFound) return { code: 127, stdout: "", stderr: String(err) };
    throw err;
  }
}

/** git <args...>, captured. */
export function git(...args: string[]): Output {
  return capture("git", ...args);
}

// --- Versions ----------------------------------------------------------------
// deno-lint-ignore no-control-regex
const ANSI = /\x1b\[[0-9;]*[A-Za-z]/g;
const VERSION = /[0-9]+(?:\.[0-9]+)*/;

/** Installed version of a tool (e.g. 2.47.1), empty if unknown. */
export function toolVersion(tool: string): string {
  const out = capture(tool, "--version");
  if (out.code === 127) return "";
  return out.stdout.replace(ANSI, "").match(VERSION)?.[0] ?? "";
}

function parts(version: string): number[] {
  const nums = version.split(/[-+]/)[0].split(".").slice(0, 3).map((n) => parseInt(n, 10) || 0);
  while (nums.length < 3) nums.push(0);
  return nums;
}

/** True if a >= b (numeric x.y.z comparison). */
export function versionGe(a: string, b: string): boolean {
  const [x, y] = [parts(a), parts(b)];
  for (let i = 0; i < 3; i++) {
    if (x[i] !== y[i]) return x[i] > y[i];
  }
  return true;
}

/** Fails (code 3) if the tool is missing or older than the minimum. */
export function requireTool(tool: string, minimum: string): void {
  if (capture(tool, "--version").code === 127) {
    die(
      EXIT_MISSING_TOOL,
      `${tool} >= ${minimum} is required but was not found in PATH. ` +
        `ci-cd-functions never installs tools: install it (e.g. 'mise use ${tool}').`,
    );
  }
  const found = toolVersion(tool);
  if (!found) {
    logWarn(`unable to read the ${tool} version (expected >= ${minimum})`);
  } else if (!versionGe(found, minimum)) {
    die(EXIT_MISSING_TOOL, `${tool} ${found} found, but the minimum supported version is ${minimum}.`);
  }
}
