import assert from 'node:assert/strict';
import { test } from 'node:test';
import { App } from 'aws-cdk-lib';
import { Match, Template } from 'aws-cdk-lib/assertions';
import { costGuardPolicy, guardrailsPolicy, regionPolicy } from './policies.ts';
import { AlertsStack, GithubDeployStack, OrgStack } from './stacks.ts';

const account = '111111111111';
const alertEmails = ['a@example.com', 'b@example.com'];

void test('each SCP fits the 5,120-character limit', () => {
  for (const policy of [guardrailsPolicy, regionPolicy, costGuardPolicy]) {
    assert.ok(JSON.stringify(policy).length <= 5120);
  }
});

void test('guardrails deny long-lived IAM credentials', () => {
  assert.ok(
    guardrailsPolicy.Statement.some(
      (s) =>
        s.Effect === 'Deny' &&
        ['iam:CreateUser', 'iam:CreateAccessKey', 'iam:CreateLoginProfile'].every((a) =>
          ([] as string[]).concat(s.Action).includes(a),
        ),
    ),
  );
});

void test('org stack: three SCPs on the root, one free trail, budget alerts', () => {
  const t = Template.fromStack(
    new OrgStack(new App(), 'Org', {
      env: { account, region: 'eu-west-2' },
      orgId: 'o-test',
      orgRootId: 'r-test',
      alertEmails,
      monthlyBudgetUsd: 50,
    }),
  );
  t.resourceCountIs('AWS::Organizations::Policy', 3);
  t.allResourcesProperties('AWS::Organizations::Policy', {
    Type: 'SERVICE_CONTROL_POLICY',
    TargetIds: ['r-test'],
  });
  t.resourceCountIs('AWS::CloudTrail::Trail', 1);
  t.hasResourceProperties('AWS::CloudTrail::Trail', {
    IsOrganizationTrail: true,
    IsMultiRegionTrail: true,
    EventSelectors: [
      { IncludeManagementEvents: true, ReadWriteType: 'All', DataResources: Match.absent() },
    ],
    InsightSelectors: Match.absent(),
    CloudWatchLogsLogGroupArn: Match.absent(),
    KMSKeyId: Match.absent(),
  });
  // Member accounts' logs land under the organisation's prefix, only from this trail.
  t.hasResourceProperties('AWS::S3::BucketPolicy', {
    PolicyDocument: {
      Statement: Match.arrayWith([
        Match.objectLike({
          Action: 's3:PutObject',
          Resource: {
            'Fn::Join': ['', [{ 'Fn::GetAtt': [Match.anyValue(), 'Arn'] }, '/AWSLogs/o-test/*']],
          },
          Condition: {
            StringEquals: Match.objectLike({ 'aws:SourceArn': Match.anyValue() }),
          },
        }),
      ]),
    },
  });
  // Nothing billed by the hour or month: no KMS key, log group or Lambda (custom resources).
  for (const type of ['AWS::KMS::Key', 'AWS::Logs::LogGroup', 'AWS::Lambda::Function'])
    t.resourceCountIs(type, 0);
  const [budget] = Object.values(t.findResources('AWS::Budgets::Budget')) as {
    Properties: { NotificationsWithSubscribers: { Notification: { Threshold: number } }[] };
  }[];
  const notes = budget?.Properties.NotificationsWithSubscribers ?? [];
  assert.deepEqual(
    notes.map((n) => n.Notification.Threshold),
    [1, 5, 50, 80, 100],
  );
});

void test('alerts: root and Identity Center everywhere, IAM changes only in us-east-1', () => {
  for (const [region, rules] of [
    ['us-east-1', 3],
    ['eu-west-2', 2],
  ] as const) {
    const t = Template.fromStack(
      new AlertsStack(new App(), 'Alerts', { env: { account, region }, alertEmails }),
    );
    t.resourceCountIs('AWS::Events::Rule', rules);
    t.resourceCountIs('AWS::SNS::Subscription', 2);
    t.hasResourceProperties('AWS::Events::Rule', {
      EventPattern: { detail: { userIdentity: { type: ['Root'] } } },
    });
    t.hasResourceProperties('AWS::Events::Rule', {
      EventPattern: Match.objectLike({
        source: ['aws.sso', 'aws.sso-directory', 'aws.identitystore'],
        detail: { readOnly: [false] },
      }),
    });
    if (region === 'us-east-1')
      t.hasResourceProperties('AWS::Events::Rule', {
        EventPattern: Match.objectLike({ source: ['aws.iam'], detail: { readOnly: [false] } }),
      });
  }
});

void test('deploy role: one repo environment, only the CDK bootstrap roles', () => {
  const t = Template.fromStack(
    new GithubDeployStack(new App(), 'Deploy', {
      env: { account, region: 'eu-west-2' },
      githubRepo: 'UndeifyLTD/Now',
      githubEnvironment: 'production',
    }),
  );
  t.hasResourceProperties('AWS::IAM::Role', {
    AssumeRolePolicyDocument: {
      Statement: [
        Match.objectLike({
          Condition: {
            StringEquals: {
              'token.actions.githubusercontent.com:aud': 'sts.amazonaws.com',
              'token.actions.githubusercontent.com:sub':
                'repo:UndeifyLTD/Now:environment:production',
            },
          },
        }),
      ],
    },
  });
  t.hasResourceProperties('AWS::IAM::Policy', {
    PolicyDocument: {
      Statement: [
        {
          Action: 'sts:AssumeRole',
          Effect: 'Allow',
          Resource: `arn:aws:iam::${account}:role/cdk-hnb659fds-*`,
        },
      ],
    },
  });
  t.resourceCountIs('AWS::Lambda::Function', 0);
});
