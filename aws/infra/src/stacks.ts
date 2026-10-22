import { Duration, Stack, type StackProps } from 'aws-cdk-lib';
import { CfnBudget } from 'aws-cdk-lib/aws-budgets';
import { ReadWriteType, Trail } from 'aws-cdk-lib/aws-cloudtrail';
import { Rule } from 'aws-cdk-lib/aws-events';
import { SnsTopic } from 'aws-cdk-lib/aws-events-targets';
import {
  Effect,
  OidcProviderNative,
  PolicyStatement,
  Role,
  WebIdentityPrincipal,
} from 'aws-cdk-lib/aws-iam';
import { CfnPolicy } from 'aws-cdk-lib/aws-organizations';
import { BlockPublicAccess, Bucket, BucketEncryption } from 'aws-cdk-lib/aws-s3';
import { Topic } from 'aws-cdk-lib/aws-sns';
import { EmailSubscription } from 'aws-cdk-lib/aws-sns-subscriptions';
import type { Construct } from 'constructs';
import { costGuardPolicy, guardrailsPolicy, regionPolicy } from './policies.ts';

export interface OrgStackProps extends StackProps {
  orgId: string;
  orgRootId: string;
  alertEmails: string[];
  monthlyBudgetUsd: number;
}

// Management account only: the policies, the one organisation trail and the budget (FND-09).
export class OrgStack extends Stack {
  constructor(scope: Construct, id: string, props: OrgStackProps) {
    super(scope, id, props);

    const policies = {
      Guardrails: guardrailsPolicy,
      Regions: regionPolicy,
      CostGuard: costGuardPolicy,
    };
    for (const [name, content] of Object.entries(policies)) {
      new CfnPolicy(this, `Scp${name}`, {
        name: `now-${name.toLowerCase()}`,
        type: 'SERVICE_CONTROL_POLICY',
        content,
        targetIds: [props.orgRootId],
      });
    }

    // The free first copy of management events for every account. No data events, Insights,
    // CloudTrail Lake, CloudWatch Logs or KMS key: each of those is billed.
    const bucket = new Bucket(this, 'TrailBucket', {
      encryption: BucketEncryption.S3_MANAGED,
      blockPublicAccess: BlockPublicAccess.BLOCK_ALL,
      enforceSSL: true,
      // shortcut: one year of audit logs, set by us not the lawyer; change when legal item 12 sets a period.
      lifecycleRules: [{ expiration: Duration.days(365) }],
    });
    new Trail(this, 'OrgTrail', {
      // With orgId, the name lets CDK let member accounts write their logs (bucket policy).
      trailName: 'now-org-trail',
      bucket,
      isOrganizationTrail: true,
      orgId: props.orgId,
      isMultiRegionTrail: true,
      includeGlobalServiceEvents: true,
      managementEvents: ReadWriteType.ALL,
      enableFileValidation: true,
      sendToCloudWatchLogs: false,
    });

    const subscribers = props.alertEmails.map((address) => ({
      subscriptionType: 'EMAIL',
      address,
    }));
    const notify = (thresholdType: string, threshold: number, notificationType = 'ACTUAL') => ({
      notification: {
        comparisonOperator: 'GREATER_THAN',
        notificationType,
        threshold,
        thresholdType,
      },
      subscribers,
    });
    // Budgets with no actions and no reports are free. Covers every account (consolidated billing).
    new CfnBudget(this, 'MonthlyBudget', {
      budget: {
        budgetName: 'now-monthly',
        budgetType: 'COST',
        timeUnit: 'MONTHLY',
        budgetLimit: { amount: props.monthlyBudgetUsd, unit: 'USD' },
      },
      notificationsWithSubscribers: [
        notify('ABSOLUTE_VALUE', 1),
        notify('ABSOLUTE_VALUE', 5),
        notify('PERCENTAGE', 50),
        notify('PERCENTAGE', 80),
        notify('PERCENTAGE', 100, 'FORECASTED'),
      ],
    });
  }
}

export interface AlertsStackProps extends StackProps {
  alertEmails: string[];
}

// Every account, in both allowed regions: email both founders on any root activity and any
// Identity Center change, and (in us-east-1, where IAM's events arrive) on any IAM change. Needs
// the organisation trail running.
export class AlertsStack extends Stack {
  constructor(scope: Construct, id: string, props: AlertsStackProps) {
    super(scope, id, props);

    const topic = new Topic(this, 'Alerts', { displayName: 'NOW AWS alert' });
    for (const address of props.alertEmails) topic.addSubscription(new EmailSubscription(address));
    const target = new SnsTopic(topic);

    new Rule(this, 'RootActivity', {
      eventPattern: {
        // AWS's docs spell the sign-in type both ways; matching both costs nothing.
        detailType: [
          'AWS API Call via CloudTrail',
          'AWS Console Sign In via CloudTrail',
          'AWS Console Signin via CloudTrail',
        ],
        detail: { userIdentity: { type: ['Root'] } },
      },
      targets: [target],
    });

    // shortcut: CDK deploys that create roles also email; filter out the CloudFormation role if it gets noisy.
    if (this.region === 'us-east-1') {
      new Rule(this, 'IamChange', {
        eventPattern: {
          source: ['aws.iam'],
          detailType: ['AWS API Call via CloudTrail'],
          // Every write, not a list of name prefixes, so DeactivateMFADevice and the like also email.
          detail: { readOnly: [false] },
        },
        targets: [target],
      });
    }

    // Identity Center is the founders' sign-in path; its events arrive in its home region, which
    // is one of the two, so the rule sits in both.
    new Rule(this, 'IdentityCenterChange', {
      eventPattern: {
        source: ['aws.sso', 'aws.sso-directory', 'aws.identitystore'],
        detailType: ['AWS API Call via CloudTrail'],
        detail: { readOnly: [false] },
      },
      targets: [target],
    });
  }
}

export interface GithubDeployStackProps extends StackProps {
  githubRepo: string;
  githubEnvironment: string;
}

// Member accounts: GitHub Actions signs in with OIDC, so no long-lived AWS key exists (FND-10).
// The role can only hand over to the CDK bootstrap roles; what a deploy may create is theirs to limit.
export class GithubDeployStack extends Stack {
  constructor(scope: Construct, id: string, props: GithubDeployStackProps) {
    super(scope, id, props);

    const host = 'token.actions.githubusercontent.com';
    const provider = new OidcProviderNative(this, 'GithubOidc', {
      url: `https://${host}`,
      clientIds: ['sts.amazonaws.com'],
    });
    const role = new Role(this, 'DeployRole', {
      roleName: 'now-github-deploy',
      maxSessionDuration: Duration.hours(1),
      assumedBy: new WebIdentityPrincipal(provider.openIdConnectProviderArn, {
        StringEquals: {
          [`${host}:aud`]: 'sts.amazonaws.com',
          // Only jobs running in this repository's named GitHub environment (production needs the other founder's approval).
          [`${host}:sub`]: `repo:${props.githubRepo}:environment:${props.githubEnvironment}`,
        },
      }),
    });
    role.addToPolicy(
      new PolicyStatement({
        effect: Effect.ALLOW,
        actions: ['sts:AssumeRole'],
        resources: [`arn:aws:iam::${this.account}:role/cdk-hnb659fds-*`],
      }),
    );
  }
}
