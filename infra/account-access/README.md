# Access for the portfolio in a shared AWS account

The account owner creates one IAM user (`portfolio-operator`) and two roles. The user can do
nothing by itself except manage its own password, MFA and access keys, and switch into the roles
with MFA. The roles can only create, change and delete resources tagged
`Project=devops-portfolio` (or named `devops-portfolio-*`) in ap-south-1. Anything without that
tag (all of the account owner's resources, default VPCs, default security groups) can be seen in
listings but never changed.

Organizations, IAM Identity Center, Control Tower, billing settings, the account plan and cost
allocation tags are explicitly denied: they stay the account owner's decisions. Creating,
joining or enabling an organization, Identity Center or Control Tower is an explicit Deny on
the user AND both roles. The read-only role keeps `organizations:DescribeOrganization`, so it
can check that the account is NOT in an organization.

All six documents pass IAM Access Analyzer `validate-policy` with no errors, warnings or
suggestions, and the IAM policy simulator confirms the denies above (checked 2026-12-09,
`ACCOUNT_ID` replaced by a dummy ID).

## ⚠ Never in this account (account owner)

- Never create or enable **AWS Organizations**, and never **accept an invitation** to join an
  organization (console: Organizations → Invitations, or an AWS email), whoever it seems to
  come from. Nothing in this setup needs one.
- Never enable **IAM Identity Center** (its console set-up creates an organization) or set up
  **AWS Control Tower** (a landing zone).

Any of these automatically switches a Free-plan account to the Paid plan, and the remaining Free
Tier credits are forfeited (confirmed by AWS Support for another account). It can't be undone.
The operator's access can't do any of this; the account owner's own logins (root, own admins)
can, because IAM policies here don't restrict them.

## Files

| File | What it is |
| --- | --- |
| `operator-self-service.json` | Policy for the user: own credentials + switch into the two roles |
| `trust-portfolio-roles.json` | Trust policy of both roles: only `portfolio-operator`, only with MFA (< 1 h old) |
| `portfolio-workload-boundary.json` | Permissions boundary every role Terraform creates must carry |
| `portfolio-admin-ec2.json` | `portfolio-admin`, part 1: EC2/VPC, tag-scoped |
| `portfolio-admin-platform.json` | `portfolio-admin`, part 2: SSM, IAM (boundary required), state bucket, budgets |
| `portfolio-readonly.json` | `portfolio-readonly`: account facts + portfolio resources, read only |

Before pasting, replace every `ACCOUNT_ID` with the 12-digit account ID (top right of the console).

## Steps for the account owner (console, ~15 minutes)

1. **Account setting (root user only):** Account → "IAM user and role access to Billing
   information" → Activate. This grants nothing by itself; it lets the budget work for IAM roles.
2. **Policies:** IAM → Policies → Create policy → JSON. Create these five, with exactly these
   names (the boundary first: the platform policy refers to it by name):
   1. `portfolio-workload-boundary` ← `portfolio-workload-boundary.json`
   2. `portfolio-admin-ec2` ← `portfolio-admin-ec2.json`
   3. `portfolio-admin-platform` ← `portfolio-admin-platform.json`
   4. `portfolio-readonly` ← `portfolio-readonly.json`
   5. `portfolio-operator-self-service` ← `operator-self-service.json`
3. **User:** IAM → Users → Create user `portfolio-operator` → "Provide user access to the AWS
   Management Console" → IAM user, custom password, "must create a new password at next
   sign-in" → Attach policies directly → only `portfolio-operator-self-service`. No groups,
   nothing else.
4. **Role `portfolio-admin`:** IAM → Roles → Create role → Custom trust policy → paste
   `trust-portfolio-roles.json` → attach `portfolio-admin-ec2` and `portfolio-admin-platform` →
   name `portfolio-admin` → create. Maximum session duration stays 1 hour.
5. **Role `portfolio-readonly`:** same trust policy, attach `portfolio-readonly`, name
   `portfolio-readonly`.
6. **Send the operator:** the account ID and the console sign-in URL (IAM dashboard). Send the
   initial password over a separate channel (not the same message). The operator signs in, sets
   a new password, adds an MFA device, then creates an access key for the CLI.
7. **Later, once the operator says the first portfolio resource exists:** Billing and Cost
   Management → Cost allocation tags → User-defined → `Project` → Activate. The tag only appears
   there up to 24 h after the first tagged resource is created, and activation takes up to 24 h
   more. It makes the portfolio's own budget (Project=devops-portfolio) work. If this account
   belongs to an AWS Organization, only the organization's management account can activate it.

## Operator CLI profiles

```ini
[profile portfolio-user]          # the access key from step 6
region = ap-south-1

[profile portfolio-new]
role_arn = arn:aws:iam::ACCOUNT_ID:role/portfolio-admin
source_profile = portfolio-user
mfa_serial = arn:aws:iam::ACCOUNT_ID:mfa/<device name>
role_session_name = portfolio-operator
duration_seconds = 3600
region = ap-south-1

[profile portfolio-new-ro]        # same, with role/portfolio-readonly
```

The session name must stay `portfolio-operator`: the admin policy only lets the role end or
resume its own Session Manager sessions (`session/portfolio-operator-*`). Terraform can't prompt
for MFA, so export the credentials first:
`eval "$(aws configure export-credentials --profile portfolio-new --format env)"`.

## Things to know

- Costs of the portfolio appear on this account's bill (about $13.65/month before tax for the
  server, disk and IP; Free Tier credits, if any, are shared by everything in the account).
- The operator can see listings of EC2 metadata (instance IDs, types, VPCs), SSM Run Command
  results and the OIDC provider list in ap-south-1: AWS has no way to hide them from a role that
  has to plan infrastructure. The operator can't read instance user data, S3 objects, secrets or
  parameters outside the portfolio.
- If the account already has a GitHub OIDC provider (`token.actions.githubusercontent.com`), the
  portfolio reuses it read-only and never changes it.
- To revoke everything: delete the user `portfolio-operator` (the roles then can't be assumed),
  or delete the two roles.
