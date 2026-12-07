#!/usr/bin/env node
// Advisory diff triage via TypeSafe/Jev.
//
// API: POST https://api.typesafe.ai/v1/systemone
//      Authorization: Bearer <key>
//      { model, state, questions: { id: { type: "noul" | "choice" | "score", ... } } }
//      -> { model, answers: { id: { type, noul | choice | score } }, usage }
// See docs.typesafe.ai/api/system-one and docs.typesafe.ai/primitives/noul.
//
// Rules this script exists to respect:
//   * Advisory only. It never changes a label, never gates a merge, never triggers a re-run.
//     A disagreement with a green test run is the interesting signal, not a verdict.
//   * Small state. The brief and the diff, nothing else: no transcript, no secrets.
//   * Silence on failure. No key, no network, a bad response -- all mean "print nothing, exit 0".
//     A run that produced a reviewable pull request must not fail because triage did.
//
// usage: jev-triage.mjs --brief PATH [--base origin/main] [--repo DIR] [--max-chars N]
// env:   TYPESAFE_API_KEY (required), TYPESAFE_URL, TYPESAFE_MODEL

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
const url = process.env.TYPESAFE_URL ?? "https://api.typesafe.ai/v1/systemone";
const model = process.env.TYPESAFE_MODEL ?? "jev-latest";
const maxChars = Number.parseInt(arg("max-chars", "24000"), 10);

let brief = "";
let diff = "";
try {
  brief = readFileSync(briefPath, "utf8").slice(0, maxChars);
  diff = execFileSync("git", ["diff", "--unified=3", `${base}...HEAD`], {
    cwd: repo,
    encoding: "utf8",
    maxBuffer: 8 * 1024 * 1024,
  }).slice(0, maxChars);
} catch (error) {
  process.stderr.write(`jev-triage: could not read state: ${error.message}\n`);
  process.exit(0);
}

if (!diff.trim()) process.exit(0);

// Criteria sharpen a noul: the model gets a definition of yes and of no rather than one sentence.
const questions = {
  addresses_task: {
    type: "noul",
    instructions: "Does the diff implement the day and part requested in the brief?",
    criteria: {
      true: "The diff solves the requested puzzle part, or makes real progress on it.",
      false: "The diff solves a different day or part, or does not address the puzzle at all.",
    },
  },
  respects_scope: {
    type: "noul",
    instructions:
      "Does the diff stay within the day's own module and its test fixtures?",
    criteria: {
      true: "Changes are confined to the day module, its fixtures, and generated registration files.",
      false: "The diff modifies unrelated days, the test harness, or other repository tooling.",
    },
  },
};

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

  const text = await response.text();
  if (!response.ok) {
    // Deliberately does not echo the request: the key lives in the header, but the state is large.
    process.stderr.write(`jev-triage: HTTP ${response.status} ${text.slice(0, 200)}\n`);
    process.exit(0);
  }

  const payload = JSON.parse(text);
  const answers = payload?.answers ?? {};
  const parts = [];
  for (const name of Object.keys(questions)) {
    const value = answers[name]?.noul;
    if (typeof value === "number") parts.push(`${name}=${value.toFixed(2)}`);
  }

  if (parts.length > 0) {
    const usage = payload?.usage;
    const tokens =
      typeof usage?.input_tokens === "number"
        ? ` [${usage.input_tokens}+${usage.output_tokens} tok]`
        : "";
    process.stdout.write(`${parts.join(" · ")} (advisory, not a gate)${tokens}\n`);
  }
} catch (error) {
  clearTimeout(timer);
  process.stderr.write(`jev-triage: ${error.name}: ${error.message}\n`);
  process.exit(0);
}
