# Step 3: Sextant on AWS (CDK)

Runs the [Sextant](https://codeberg.org/DAWO/DAWO-Sextant) fleet console for
this repository's devices on AWS. One CDK stack, in `cdk/`.

## What it creates

| Part | What it is | Rough cost (eu-central-1) |
|---|---|---|
| EC2 `t4g.medium`, NixOS, 80 GB encrypted disk | The console, its PostgreSQL, the validation gate, Caddy for HTTPS | about $25 + $7 a month |
| Elastic IP | A fixed address; the console is `https://<ip-with-dashes>.sslip.io` unless you give a domain | about $4 a month |
| Cognito user pool | Sign-in. You are added as the first owner | free at this size |
| 3 Secrets Manager secrets | Cognito client secret, GitHub token, console key backup | about $1.20 a month |
| VPC with one public subnet | No NAT gateway | free |

About €35 to €40 a month while it runs. Stopping the instance when you are
not using it saves most of the EC2 part.

The server is arm64 (Graviton) on purpose. Sextant checks each change by
building the devices it touches, and the MacBook is arm64, so an arm server
builds it natively. The server's NixOS configuration is
[`server/sextant-aws.nix`](../server/sextant-aws.nix) in this repository: the
instance pulls it from GitHub on first boot, so the repository must be on
GitHub before you deploy.

There is no SSH. You reach a shell with AWS Systems Manager Session Manager.

## Before you deploy

- AWS CLI signed in to your account (`aws sts get-caller-identity` works),
  Node.js 20 or newer.
- This repository pushed to GitHub (public).
- A **fine-grained GitHub token** for the console: *Settings → Developer
  settings → Fine-grained tokens*, repository access *Only dawo-fleet*,
  permission *Contents: Read and write*. The console commits every change
  you make there.

## Deploy

```sh
cd infra/cdk
npm install
npx cdk bootstrap        # once per account and region
npx cdk deploy \
  -c fleetRepoUrl=https://github.com/<you>/dawo-fleet.git \
  -c ownerEmail=<your e-mail>
```

Set the region with `AWS_REGION` (default `eu-central-1`). Optional:
`-c instanceType=t4g.large` for faster builds, `-c domainName=fleet.example.nl`
to use your own name (point its A record at the `PublicIp` output),
`-c amiId=ami-...` if the NixOS image lookup finds nothing in your region.

Then put the GitHub token in, so the console may push:

```sh
aws secretsmanager put-secret-value \
  --secret-id dawo/sextant/github-token --secret-string '<token>'
```

The instance's first boot downloads and builds its configuration, which takes
about 10 to 20 minutes. It retries the token every 30 seconds, so the order
does not matter.

## Sign in

Cognito e-mails you a temporary password. Open the `ConsoleUrl` output,
choose *Sign in with SSO*, sign in with your e-mail and that password, and
set a new one. You are an owner through the `sextant-owners` group. Turning on
an authenticator app (MFA) for your account is recommended.

The console then pushes a starter `fleet.json` into the repository if it has
none. Adding the MacBook is step 4.

## Look inside the server

```sh
aws ssm start-session --target <InstanceId>
sudo journalctl -u sextant-secrets -u sextant -u caddy -f
```

To change the server: change `server/sextant-aws.nix`, push, then on the
server run
`sudo nixos-rebuild switch --flake /etc/nixos#sextant --recreate-lock-file`.

## Keys you must keep

`dawo/sextant/console-keys` holds `SEXTANT_SECRET_KEY`, which seals the disk
recovery keys the console stores. The stack keeps that secret even when you run
`cdk destroy`, but store a copy outside AWS as well, such as in a password
manager:

```sh
aws secretsmanager get-secret-value --secret-id dawo/sextant/console-keys \
  --query SecretString --output text
```

## Remove it

```sh
npx cdk destroy
```

This removes everything except the console key backup. Delete that secret by
hand once you are sure you no longer need it.
