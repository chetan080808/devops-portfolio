#!/usr/bin/env node
/**
 * Pre-apply guard for the shared AWS account: run on EVERY plan before it is applied.
 *
 *   terraform plan -out=x.tfplan
 *   terraform show -json x.tfplan | node scripts/tf-guard.mjs [--creates-only]
 *   node scripts/tf-guard.mjs plan.json [--creates-only]
 *
 * Fails (exit 1) when the plan could touch anything that isn't the portfolio's:
 * - the aws provider has no allowed_account_ids (it must refuse every other account), or the plan
 *   is for a retired account (the old account's state: applying would replace the running node);
 * - any resource is imported (Terraform must only manage what it created itself);
 * - any aws_default_* resource (they adopt and modify resources AWS created);
 * - any managed resource that supports tags without tags_all.Project = devops-portfolio, before
 *   AND after the change (aws_instance: volume_tags too), or with tags unknown at plan time;
 * - any resource type that can't carry tags and isn't on the UNTAGGABLE list below (e.g. a
 *   managed-policy attachment, which the account's policies forbid anyway);
 * - with --creates-only (the first apply): any update, delete or replace.
 */
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";

const PROJECT = "devops-portfolio";
// SHA-256 of retired account IDs (kept out of the public repo). Same list in tf-preflight.mjs
// and the account_id validation in both stacks' variables.tf.
const RETIRED = new Set(["65eb4f94756270308cefb56278086f6e679281310db6e3c188ce8ca7da4396f3"]);
// Types without tags, reviewed one by one: each only configures a tagged parent resource.
const UNTAGGABLE = new Set([
  "aws_route_table_association",
  "aws_iam_role_policy",
  "aws_s3_bucket_ownership_controls",
  "aws_s3_bucket_public_access_block",
  "aws_s3_bucket_versioning",
  "aws_s3_bucket_server_side_encryption_configuration",
  "aws_s3_bucket_lifecycle_configuration",
  "aws_s3_bucket_policy",
]);

const args = process.argv.slice(2);
const createsOnly = args.includes("--creates-only");
const file = args.find((a) => !a.startsWith("--"));
const plan = JSON.parse(readFileSync(file ?? 0, "utf8"));

const failures = [];
const fail = (msg) => failures.push(msg);

// 1. The provider is pinned to one account.
const aws = plan.configuration?.provider_config?.aws;
if (!aws) fail("no aws provider configuration in the plan");
else if (!aws.expressions?.allowed_account_ids) fail("aws provider has no allowed_account_ids");
const account = String(plan.variables?.account_id?.value ?? "");
if (!account) fail("plan has no account_id variable");
else if (RETIRED.has(createHash("sha256").update(account).digest("hex"))) {
  fail("plan is for a retired account (old state): use the separate clone for the new account");
}

// 2–5. Every managed resource in the plan (no-ops included: they show what stays managed).
const changes = (plan.resource_changes ?? []).filter((rc) => rc.mode === "managed");
const counts = {};
for (const rc of changes) {
  const { address, type, change } = rc;
  const actions = change.actions.join("+");
  counts[actions] = (counts[actions] ?? 0) + 1;

  if (change.importing) fail(`${address}: imported (only resources Terraform creates)`);
  if (type.startsWith("aws_default_")) fail(`${address}: aws_default_* adopts an AWS-created resource`);
  if (createsOnly && !["create", "no-op"].includes(actions)) {
    fail(`${address}: ${actions} (first apply must only create)`);
  }

  for (const [side, obj, unknown] of [
    ["before", change.before, null],
    ["after", change.after, change.after_unknown],
  ]) {
    if (!obj) continue; // no before on create, no after on delete
    if (!("tags_all" in obj)) {
      if (!UNTAGGABLE.has(type)) fail(`${address}: type has no tags and isn't on the reviewed list`);
      continue;
    }
    for (const key of type === "aws_instance" ? ["tags_all", "volume_tags"] : ["tags_all"]) {
      if (unknown?.[key] === true) fail(`${address}: ${key} unknown at plan time (${side})`);
      else if (obj[key]?.Project !== PROJECT) {
        fail(`${address}: ${key}.Project is ${JSON.stringify(obj[key]?.Project)} (${side})`);
      }
    }
  }
}

console.log(
  `${changes.length} managed resources: ` +
    Object.entries(counts)
      .map(([a, n]) => `${n} ${a}`)
      .join(", "),
);
if (failures.length) {
  console.error(`\nGUARD FAILED (${failures.length}):`);
  for (const f of failures) console.error(`  ✗ ${f}`);
  process.exit(1);
}
console.log(`guard ok: one account, no imports, no aws_default_*, every resource Project=${PROJECT}` +
  (createsOnly ? ", creates only" : ""));
