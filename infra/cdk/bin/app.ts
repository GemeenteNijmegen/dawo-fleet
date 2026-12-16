#!/usr/bin/env node
import * as cdk from 'aws-cdk-lib';
import { SextantStack } from '../lib/sextant-stack';

const app = new cdk.App();
new SextantStack(app, 'DawoSextant', {
  // An explicit account and region: the NixOS AMI is looked up per region.
  env: {
    account: process.env.CDK_DEFAULT_ACCOUNT,
    region: process.env.CDK_DEFAULT_REGION ?? 'eu-central-1',
  },
  fleetRepoUrl: app.node.tryGetContext('fleetRepoUrl'),
  ownerEmail: app.node.tryGetContext('ownerEmail'),
  instanceType: app.node.tryGetContext('instanceType'),
  domainName: app.node.tryGetContext('domainName') || undefined,
  cognitoDomainPrefix: app.node.tryGetContext('cognitoDomainPrefix') || undefined,
  amiId: app.node.tryGetContext('amiId') || undefined,
});
