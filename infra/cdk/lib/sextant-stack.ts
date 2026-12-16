import * as cdk from 'aws-cdk-lib';
import { Construct } from 'constructs';
import * as ec2 from 'aws-cdk-lib/aws-ec2';
import * as iam from 'aws-cdk-lib/aws-iam';
import * as cognito from 'aws-cdk-lib/aws-cognito';
import * as secretsmanager from 'aws-cdk-lib/aws-secretsmanager';

export interface SextantStackProps extends cdk.StackProps {
  /** HTTPS URL of the public fleet repository the console manages. */
  fleetRepoUrl: string;
  /** E-mail of the first console owner; Cognito mails them a temporary password. */
  ownerEmail: string;
  /** Graviton (arm64) instance type. The gate builds aarch64 devices natively. */
  instanceType: string;
  /** Your own DNS name for the console. Leave out to use <elastic-ip>.sslip.io. */
  domainName?: string;
  /** Prefix for the Cognito hosted sign-in domain; must be unique in the region. */
  cognitoDomainPrefix?: string;
  /** A specific NixOS AMI id, if the lookup finds none in your region. */
  amiId?: string;
}

// NixOS publishes its AMIs from this account (see nixos.github.io/amis).
const NIXOS_AMI_OWNER = '427812963091';
const OWNER_GROUP = 'sextant-owners';
const SECRET_NAMES = {
  oidcClientSecret: 'dawo/sextant/oidc-client-secret',
  githubToken: 'dawo/sextant/github-token',
  consoleKeys: 'dawo/sextant/console-keys',
};

export class SextantStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props: SextantStackProps) {
    super(scope, id, props);

    if (!props.fleetRepoUrl || props.fleetRepoUrl.includes('/OWNER/')) {
      throw new Error('Set the fleetRepoUrl context to your dawo-fleet repository (cdk.json or -c fleetRepoUrl=...).');
    }
    if (!props.ownerEmail) {
      throw new Error('Set the ownerEmail context: the first person who may sign in to the console (-c ownerEmail=...).');
    }

    // Network: one public subnet, no NAT gateway (the instance has its own
    // public address), so the network itself costs nothing.
    const vpc = new ec2.Vpc(this, 'Vpc', {
      maxAzs: 1,
      natGateways: 0,
      subnetConfiguration: [{ name: 'public', subnetType: ec2.SubnetType.PUBLIC }],
    });

    const sg = new ec2.SecurityGroup(this, 'ConsoleSg', {
      vpc,
      description: 'Sextant console: HTTPS, and HTTP for the certificate challenge',
    });
    sg.addIngressRule(ec2.Peer.anyIpv4(), ec2.Port.tcp(443), 'HTTPS');
    sg.addIngressRule(ec2.Peer.anyIpv4(), ec2.Port.tcp(80), 'ACME HTTP challenge, redirect');
    // No SSH: shell access goes through Systems Manager Session Manager.

    const eip = new ec2.CfnEIP(this, 'Ip', { domain: 'vpc' });
    const hostName =
      props.domainName ?? cdk.Fn.join('', [cdk.Fn.join('-', cdk.Fn.split('.', eip.attrPublicIp)), '.sslip.io']);
    const publicUrl = cdk.Fn.join('', ['https://', hostName]);

    // Sign-in: a Cognito user pool. Only an administrator adds people.
    const userPool = new cognito.UserPool(this, 'Users', {
      userPoolName: 'dawo-sextant',
      selfSignUpEnabled: false,
      signInAliases: { email: true },
      mfa: cognito.Mfa.OPTIONAL,
      mfaSecondFactor: { otp: true, sms: false },
      passwordPolicy: { minLength: 12 },
      accountRecovery: cognito.AccountRecovery.EMAIL_ONLY,
      removalPolicy: cdk.RemovalPolicy.DESTROY,
    });
    userPool.addDomain('Domain', {
      cognitoDomain: {
        domainPrefix: props.cognitoDomainPrefix ?? `dawo-sextant-${cdk.Aws.ACCOUNT_ID}`,
      },
    });
    const client = userPool.addClient('Console', {
      generateSecret: true,
      oAuth: {
        flows: { authorizationCodeGrant: true },
        scopes: [cognito.OAuthScope.OPENID, cognito.OAuthScope.EMAIL, cognito.OAuthScope.PROFILE],
        callbackUrls: [cdk.Fn.join('', [publicUrl, '/callback'])],
        logoutUrls: [publicUrl],
      },
      supportedIdentityProviders: [cognito.UserPoolClientIdentityProvider.COGNITO],
    });
    const ownersGroup = new cognito.CfnUserPoolGroup(this, 'Owners', {
      userPoolId: userPool.userPoolId,
      groupName: OWNER_GROUP,
      description: 'Owners of the Sextant console',
    });
    const owner = new cognito.CfnUserPoolUser(this, 'FirstOwner', {
      userPoolId: userPool.userPoolId,
      username: props.ownerEmail,
      userAttributes: [
        { name: 'email', value: props.ownerEmail },
        { name: 'email_verified', value: 'true' },
      ],
      desiredDeliveryMediums: ['EMAIL'],
    });
    const membership = new cognito.CfnUserPoolUserToGroupAttachment(this, 'FirstOwnerIsOwner', {
      userPoolId: userPool.userPoolId,
      groupName: OWNER_GROUP,
      username: props.ownerEmail,
    });
    membership.addResourceDependency(owner);
    membership.addResourceDependency(ownersGroup);

    const issuer = `https://cognito-idp.${this.region}.amazonaws.com/${userPool.userPoolId}`;

    // Secrets. The instance reads them at start; none enters the Nix store
    // or this template in clear text.
    const oidcSecret = new secretsmanager.Secret(this, 'OidcClientSecret', {
      secretName: SECRET_NAMES.oidcClientSecret,
      secretStringValue: client.userPoolClientSecret,
    });
    const githubToken = new secretsmanager.Secret(this, 'GithubToken', {
      secretName: SECRET_NAMES.githubToken,
      description: 'Fine-grained GitHub token with Contents read/write on the fleet repository. Put it in after deploying.',
      secretStringValue: cdk.SecretValue.unsafePlainText('REPLACE_WITH_GITHUB_TOKEN'),
    });
    const consoleKeys = new secretsmanager.Secret(this, 'ConsoleKeys', {
      secretName: SECRET_NAMES.consoleKeys,
      description: 'Backup of the console keys. SEXTANT_SECRET_KEY seals the LUKS recovery keys: keep a copy elsewhere too.',
      secretStringValue: cdk.SecretValue.unsafePlainText('{}'),
      // Losing this makes sealed recovery keys unreadable.
      removalPolicy: cdk.RemovalPolicy.RETAIN,
    });
    // CDK must not reset the token or the keys on a later deploy.
    for (const s of [githubToken, consoleKeys]) {
      (s.node.defaultChild as secretsmanager.CfnSecret).addOverride('UpdateReplacePolicy', 'Retain');
    }

    const role = new iam.Role(this, 'InstanceRole', {
      assumedBy: new iam.ServicePrincipal('ec2.amazonaws.com'),
      managedPolicies: [iam.ManagedPolicy.fromAwsManagedPolicyName('AmazonSSMManagedInstanceCore')],
    });
    oidcSecret.grantRead(role);
    githubToken.grantRead(role);
    consoleKeys.grantRead(role);
    consoleKeys.grantWrite(role);

    // The instance configures itself: user data writes a two-file flake to
    // /etc/nixos that pulls the server module from the fleet repository, and
    // switches to it. NixOS's amazon-init runs a user-data script once.
    const site = {
      hostName,
      region: this.region,
      oidcIssuer: issuer,
      oidcClientId: client.userPoolClientId,
      ownerGroup: OWNER_GROUP,
      fleetRepoUrl: props.fleetRepoUrl,
      secrets: SECRET_NAMES,
    };
    const fleetFlakeUrl = 'git+' + props.fleetRepoUrl.replace(/\.git$/, '');
    const userData = ec2.UserData.custom(
      cdk.Fn.join('', [
        '#!/bin/sh\nset -eu\nmkdir -p /etc/nixos\ncat > /etc/nixos/site.json <<\'SITE\'\n',
        cdk.Stack.of(this).toJsonString(site),
        '\nSITE\n',
        `cat > /etc/nixos/flake.nix <<'FLAKE'
{
  inputs.fleet.url = "${fleetFlakeUrl}";
  outputs = { fleet, ... }: {
    nixosConfigurations.sextant =
      fleet.lib.mkSextantServer (builtins.fromJSON (builtins.readFile ./site.json));
  };
}
FLAKE
export NIX_CONFIG="experimental-features = nix-command flakes"
nixos-rebuild switch --flake /etc/nixos#sextant
`,
      ]),
    );

    // The newest official NixOS arm64 image. Its release does not matter
    // much: the first boot switches to the fleet repository's pinned NixOS.
    const machineImage = props.amiId
      ? ec2.MachineImage.genericLinux({ [this.region]: props.amiId })
      : ec2.MachineImage.lookup({
          name: 'nixos/2*-aarch64-linux',
          owners: [NIXOS_AMI_OWNER],
          filters: { architecture: ['arm64'] },
        });

    const instance = new ec2.Instance(this, 'Console', {
      vpc,
      vpcSubnets: { subnetType: ec2.SubnetType.PUBLIC },
      instanceType: new ec2.InstanceType(props.instanceType),
      machineImage,
      securityGroup: sg,
      role,
      userData,
      requireImdsv2: true,
      blockDevices: [
        {
          deviceName: '/dev/xvda',
          volume: ec2.BlockDeviceVolume.ebs(80, {
            volumeType: ec2.EbsDeviceVolumeType.GP3,
            encrypted: true,
          }),
        },
      ],
    });
    new ec2.CfnEIPAssociation(this, 'IpAssociation', {
      allocationId: eip.attrAllocationId,
      instanceId: instance.instanceId,
    });

    new cdk.CfnOutput(this, 'ConsoleUrl', { value: publicUrl });
    new cdk.CfnOutput(this, 'InstanceId', { value: instance.instanceId });
    new cdk.CfnOutput(this, 'GithubTokenSecret', { value: githubToken.secretName });
    new cdk.CfnOutput(this, 'PublicIp', { value: eip.attrPublicIp });
  }
}
