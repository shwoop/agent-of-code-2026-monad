#!/usr/bin/env node
// Advisory diff triage via TypeSafe/Jev.
//
// EXPERIMENTAL AND UNVERIFIED. The request shape below is a guess at the TypeSafe API; it has not
// been exercised against a live key. Override the endpoint with TYPESAFE_URL once you have confirmed
// the real shape from your TypeSafe docs, and treat the output as a hint only.
//
// Rules this script exists to respect:
//   * Advisory only. It never changes a label, never gates a merge, never triggers a re-run.
//   * Small state. The diff and the brief, nothing else: no transcript, no secrets.
//   * Silence on failure. No key, no network, a bad response -- all mean "print nothing, exit 0".
//     A run that produced a reviewable pull request must not fail because triage did.
//
// usage: jev-triage.mjs --brief PATH [--base origin/main] [--repo DIR]
// env:   TYPESAFE_API_KEY (required), TYPESAFE_URL (optional), TYPESAFE_MODEL (optional)

import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";

function arg(name, fallback = "") {
  const i = process.argv.indexOf(`--${name}`);
  return i === -1 ? fallback : (process.argv[i + 1] ?? fallback);
}

const apiKey = process.env.TYPESAFE_API_KEY ?? "";
if (!apiKey) process.exit(0); // not configured: nothing to say

const briefPath = arg("brief");
if (!briefPath) {
  process.stderr.write("jev-triage: --brief is required\n");
  process.exit(0);
}

const repo = arg("repo", process.cwd());
const base = arg("base", "origin/main");
const url = process.env.TYPESAFE_URL ?? "https://api.typesafe.ai/v1/evaluate";
const model = process.env.TYPESAFE_MODEL ?? "jev-latest";

let brief = "";
let diff = "";
try {
  brief = readFileSync(briefPath, "utf8").slice(0, 12000);
  diff = execFileSync("git", ["diff", "--unified=3", `${base}...HEAD`], {
    cwd: repo,
    encoding: "utf8",
    maxBuffer: 8 * 1024 * 1024,
  }).slice(0, 24000);
} catch (error) {
  process.stderr.write(`jev-triage: could not read state: ${error.message}\n`);
  process.exit(0);
}

if (!diff.trim()) process.exit(0);

const questions = {
  addresses_task: {
    type: "noul",
    instructions:
      "Does the diff implement the day and part requested in the brief, rather than something else?",
  },
  respects_scope: {
    type: "noul",
    instructions:
      "Does the diff stay within the day's own module and its test fixtures, without touching unrelated days or harness files?",
  },
};

// The key goes in a header, never in the body, and never in the log.
const controller = new AbortController();
const timer = setTimeout(() => controller.abort(), 20000);

try {
  const response = await fetch(url, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      authorization: `Bearer ${apiKey}`,
    },
    body: JSON.stringify({
      model,
      state: { brief, diff },
      questions,
    }),
    signal: controller.signal,
  });
  clearTimeout(timer);

  if (!response.ok) {
    process.stderr.write(`jev-triage: HTTP ${response.status}\n`);
    process.exit(0);
  }

  const payload = await response.json();
  const results = payload?.results ?? {};
  const parts = Object.entries(questions)
    .map(([name]) => {
      const value =
        results[name]?.probability ??
        results[name]?.confidence ??
        results[name]?.value;
      return typeof value === "number"
        ? `${name}=${value.toFixed(2)}`
        : null;
    })
    .filter(Boolean);

  if (parts.length > 0) {
    process.stdout.write(`${parts.join(" · ")} (advisory, not a gate)\n`);
  }
} catch (error) {
  clearTimeout(timer);
  process.stderr.write(`jev-triage: ${error.name}: ${error.message}\n`);
  process.exit(0);
}
