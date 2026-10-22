# aws/infra

AWS set up as code with AWS CDK in TypeScript (FND-09, FND-10). No long-lived AWS key exists anywhere.

What is here now (FND-09):
- `NowOrg` (management account, London): three service control policies (SCPs) on the organisation root, one organisation CloudTrail trail, and the monthly budget.
  - **Guardrails:** no account can leave the organisation, stop or change CloudTrail, or change S3 Block Public Access.
  - **Regions:** only `eu-west-2` and `us-east-1`.
  - **Cost guard:** no services that bill by the hour or month without a founder's OK (servers, NAT gateways, load balancers, databases, KMS keys, Secrets Manager, GuardDuty, extra trails, and similar).
- `NowAlerts-*` (every account, both regions): emails both founders on any root activity, and on any IAM change (`us-east-1`).
- `NowGithubDeploy-*` (each member account): the role GitHub Actions signs in to through OIDC, for one GitHub environment (`development`, `staging`, `production`). It can only hand over to the CDK bootstrap roles.

SCPs never apply to the management account. **Nothing runs in the management account** except what `NowOrg` creates.

## Commands
- `pnpm --filter @now/aws-infra test`: checks the templates, with no AWS access.
- `pnpm --filter @now/aws-infra exec cdk synth`: needs every value in `cdk.json` filled in, and refuses to run otherwise.

## First deploy (Isaac, once)
Nothing here has been deployed. Every step below is done by hand, in this order.

1. **Console set-up.** Lock the management account's root login with a hardware key. Create the Organization with all features, then:
   - turn on IAM Identity Center (`eu-west-2`);
   - create the `now-dev`, `now-staging` and `now-prod` accounts;
   - turn on centralized root access, then remove the member accounts' root logins.
2. **Two Organization switches:**
   - `aws organizations enable-policy-type --root-id <r-...> --policy-type SERVICE_CONTROL_POLICY`
   - `aws organizations enable-aws-service-access --service-principal cloudtrail.amazonaws.com`
3. **In each member account, turn on S3 Block Public Access for the account.** The guardrail SCP blocks changing it afterwards, including turning it on.
4. **Fill in `cdk.json`:** the account IDs, `orgId`, `orgRootId`, and `alertEmails` (comma-separated). Commit it.
5. **Bootstrap** each account in both regions with an Identity Center admin profile:
   `cdk bootstrap aws://<account>/eu-west-2 aws://<account>/us-east-1 --profile <profile>`
   This creates an S3 bucket and an empty ECR repository per region (about $0 while empty).
6. **Deploy, in this order:**
   1. `NowOrg`. The alerts need its trail running.
   2. The `NowAlerts-*` stacks.
   3. The `NowGithubDeploy-*` stacks.

   Run `cdk diff` before each deploy.
7. **Confirm the subscription emails:** 8 topics × each address.

## Cost
- **Free:** Organizations, SCPs, Identity Center, budgets with no actions or reports, the first copy of CloudTrail management events, EventBridge rules on AWS events, SNS email (1,000 a month), IAM and OIDC.
- **Not free, but cents:** S3 storage and write requests for the trail's logs and the bootstrap buckets. They are paid from the sign-up credits first.
- **Creating the Organization moves the account from the Free plan to the Paid plan** (AWS docs, checked 2026-10-22). On the Free plan, the account closes after 6 months or when the credits run out, so a beta can't stay on it. The budget emails at $1 and $5 are the alarm.
