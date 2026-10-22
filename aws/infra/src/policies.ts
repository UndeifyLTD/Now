// Service control policies (FND-09, system architecture RV4-03). They apply to every member
// account and never to the management account, so the management account runs nothing.

export const allowedRegions = ['eu-west-2', 'us-east-1'];

export const guardrailsPolicy = {
  Version: '2012-10-17',
  Statement: [
    {
      Sid: 'DenyLeaveOrganization',
      Effect: 'Deny',
      Action: 'organizations:LeaveOrganization',
      Resource: '*',
    },
    {
      Sid: 'ProtectCloudTrail',
      Effect: 'Deny',
      Action: [
        'cloudtrail:StopLogging',
        'cloudtrail:DeleteTrail',
        'cloudtrail:UpdateTrail',
        'cloudtrail:PutEventSelectors',
      ],
      Resource: '*',
    },
    // No long-lived credentials (FND-10, T-30): people sign in through Identity Center, GitHub through OIDC.
    {
      Sid: 'DenyLongLivedCredentials',
      Effect: 'Deny',
      Action: ['iam:CreateUser', 'iam:CreateAccessKey', 'iam:CreateLoginProfile'],
      Resource: '*',
    },
    // Also covers deleting the account's Block Public Access setting. Turn it on in each account before this applies.
    {
      Sid: 'KeepS3BlockPublicAccess',
      Effect: 'Deny',
      Action: 's3:PutAccountPublicAccessBlock',
      Resource: '*',
    },
  ],
};

export const regionPolicy = {
  Version: '2012-10-17',
  Statement: [
    {
      Sid: 'DenyOtherRegions',
      Effect: 'Deny',
      // Global services answer from us-east-1 or have no region; never block them.
      NotAction: [
        'account:*',
        'aws-portal:*',
        'budgets:*',
        'ce:*',
        'cloudfront:*',
        'health:*',
        'iam:*',
        'organizations:*',
        'pricing:*',
        'route53:*',
        'route53domains:*',
        's3:GetAccountPublic*',
        's3:ListAllMyBuckets',
        's3:PutAccountPublic*',
        'shield:*',
        'sso:*',
        'sts:*',
        'support:*',
        'waf:*',
        'wafv2:*',
      ],
      Resource: '*',
      Condition: { StringNotEquals: { 'aws:RequestedRegion': allowedRegions } },
    },
  ],
};

// Keeps the beta at about $0 (FND-09): anything here costs money by the hour or month, or needs a
// founder's OK first. Lifting one means changing this file in a reviewed pull request.
export const costGuardPolicy = {
  Version: '2012-10-17',
  Statement: [
    {
      Sid: 'DenyPaidServicesWithoutFounderOk',
      Effect: 'Deny',
      Action: [
        // A second copy of CloudTrail events is billed; the organisation trail is the free first copy.
        'cloudtrail:CreateTrail',
        'cloudtrail:CreateEventDataStore',
        'cloudtrail:PutInsightSelectors',
        'ec2:RunInstances',
        'ec2:RequestSpotInstances',
        'ec2:CreateFleet',
        'ec2:CreateNatGateway',
        'ec2:AllocateAddress',
        'ec2:CreateVpcEndpoint',
        'ec2:PurchaseReservedInstancesOffering',
        'elasticloadbalancing:CreateLoadBalancer',
        'rds:CreateDBInstance',
        'rds:CreateDBCluster',
        'elasticache:CreateCacheCluster',
        'elasticache:CreateServerlessCache',
        'es:CreateDomain',
        'redshift:CreateCluster',
        'sagemaker:Create*',
        'kms:CreateKey',
        'secretsmanager:CreateSecret',
        'guardduty:CreateDetector',
        'securityhub:EnableSecurityHub',
        'config:PutConfigurationRecorder',
        'macie2:EnableMacie',
        'inspector2:Enable',
        'detective:CreateGraph',
        'shield:CreateSubscription',
        'savingsplans:CreateSavingsPlan',
        'aws-marketplace:Subscribe',
        'route53domains:RegisterDomain',
      ],
      Resource: '*',
    },
  ],
};
