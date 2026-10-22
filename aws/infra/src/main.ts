import { App } from 'aws-cdk-lib';
import { allowedRegions } from './policies.ts';
import { AlertsStack, GithubDeployStack, OrgStack } from './stacks.ts';

// The account IDs and organisation IDs exist only after Isaac creates the Organization (FND-09),
// so they come from cdk.json's context, filled in then. Synth refuses to run with any missing.
const app = new App();
const read = (key: string): string => {
  const value: unknown = app.node.tryGetContext(key);
  if (typeof value !== 'string' || value === '')
    throw new Error(`cdk.json context "${key}" is not set (aws/infra/README.md)`);
  return value;
};

const management = read('managementAccount');
const alertEmails = read('alertEmails')
  .split(',')
  .map((email) => email.trim());
const members = {
  development: read('devAccount'),
  staging: read('stagingAccount'),
  production: read('prodAccount'),
};

new OrgStack(app, 'NowOrg', {
  env: { account: management, region: 'eu-west-2' },
  orgId: read('orgId'),
  orgRootId: read('orgRootId'),
  alertEmails,
  monthlyBudgetUsd: Number(read('monthlyBudgetUsd')),
  terminationProtection: true,
});

for (const [name, account] of [['Management', management], ...Object.entries(members)] as const) {
  for (const region of allowedRegions) {
    new AlertsStack(app, `NowAlerts-${name}-${region}`, { env: { account, region }, alertEmails });
  }
}

for (const [environment, account] of Object.entries(members)) {
  new GithubDeployStack(app, `NowGithubDeploy-${environment}`, {
    env: { account, region: 'eu-west-2' },
    githubRepo: read('githubRepo'),
    githubEnvironment: environment,
  });
}
