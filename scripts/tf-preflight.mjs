#!/usr/bin/env node
/**
 * Pre-plan check for the shared AWS account: run BEFORE every `terraform plan` / `apply`.
 *
 *   eval "$(aws configure export-credentials --profile portfolio-new --format env)"
 *   node scripts/tf-preflight.mjs infra/terraform/main
 *   node scripts/tf-preflight.mjs infra/terraform/bootstrap [--local-state]
 *
 * The new-account work happens in a SEPARATE CLONE of the repository. The original working
 * folder still holds the old account's backend (.terraform/, backend.hcl): planning this
 * configuration against that state would replace the running node. Refuses (exit 1) when:
 * - terraform.tfvars has no account_id, or it is a retired account;
 * - the AWS credentials in the environment belong to another account than account_id;
 * - backend.hcl or the initialised backend (.terraform/terraform.tfstate) names a state bucket
 *   other than devops-portfolio-tfstate-<account_id> (e.g. the old account's);
 * - there is no S3 backend, unless --local-state (bootstrap's first apply only).
 */
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

// SHA-256 of retired account IDs (kept out of the public repo). Same list in tf-guard.mjs and
// the account_id validation in both stacks' variables.tf.
const RETIRED = new Set(["65eb4f94756270308cefb56278086f6e679281310db6e3c188ce8ca7da4396f3"]);
const retired = (id) => RETIRED.has(createHash("sha256").update(id).digest("hex"));
const ACCOUNT_IN_BUCKET = /^devops-portfolio-tfstate-(\d{12})$/;

const args = process.argv.slice(2);
const dir = args.find((a) => !a.startsWith("--"));
const localState = args.includes("--local-state");
if (!dir) {
  console.error("usage: tf-preflight.mjs <stack dir> [--local-state]");
  process.exit(2);
}

const failures = [];
const fail = (msg) => failures.push(msg);
const read = (file) => (existsSync(join(dir, file)) ? readFileSync(join(dir, file), "utf8") : null);

// 1. The account this stack is meant for.
const account = read("terraform.tfvars")?.match(/^\s*account_id\s*=\s*"(\d{12})"/m)?.[1];
if (!account) fail("terraform.tfvars has no account_id");
else if (retired(account)) fail("account_id in terraform.tfvars is a retired account");

// 2. The credentials Terraform will use.
let caller = null;
try {
  caller = execFileSync("aws", ["sts", "get-caller-identity", "--query", "Account", "--output", "text"], {
    encoding: "utf8",
  }).trim();
} catch {
  fail("no usable AWS credentials (export them from the portfolio-new profile first)");
}
if (caller && retired(caller)) fail("AWS credentials belong to a retired account");
else if (caller && account && caller !== account) fail(`AWS credentials are for another account than account_id`);

// 3. Every state bucket this folder could use.
const buckets = [];
const hcl = read("backend.hcl")?.match(/^\s*bucket\s*=\s*"([^"]+)"/m)?.[1];
if (hcl) buckets.push(["backend.hcl", hcl]);
const init = read(join(".terraform", "terraform.tfstate"));
const backend = init ? JSON.parse(init).backend : null;
if (backend?.type === "s3") buckets.push([".terraform (initialised backend)", backend.config?.bucket ?? ""]);
else if (!localState) fail("no S3 backend initialised (terraform init -backend-config=backend.hcl)");

for (const [where, bucket] of buckets) {
  const owner = bucket.match(ACCOUNT_IN_BUCKET)?.[1];
  if (!owner) fail(`${where}: unexpected state bucket name`);
  else if (retired(owner)) fail(`${where}: state bucket of a retired account (use a separate clone)`);
  else if (account && owner !== account) fail(`${where}: state bucket of another account than account_id`);
}

if (failures.length) {
  console.error(`PREFLIGHT FAILED (${dir}):`);
  for (const f of failures) console.error(`  ✗ ${f}`);
  process.exit(1);
}
console.log(
  `preflight ok (${dir}): credentials, account_id and state bucket all name the same, non-retired account` +
    (localState && !backend ? " (local state)" : ""),
);
