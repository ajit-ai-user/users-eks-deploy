# Users App on Amazon EKS

A Java Spring Boot API and a React UI, deployed to Amazon EKS in `ap-southeast-2`.

| Repo | What it holds |
|---|---|
| [users-api](https://github.com/ajit-ai-user/users-api) | Spring Boot, `GET /api/users` on port 8080 |
| [users-ui](https://github.com/ajit-ai-user/users-ui) | React table, served by nginx on port 80 |
| users-eks-deploy (this repo) | Cluster config, Kubernetes manifests, scripts, architecture |

## How traffic flows

```
Browser -> AWS load balancer (port 80) -> users-ui pod (nginx)
            /        -> React static files
            /api/*   -> users-api-svc:8080 -> users-api pod (Spring Boot)
```

Diagrams: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (drawn on GitHub) and the [full HTML diagram](https://ajit-ai-user.github.io/users-eks-deploy/docs/architecture.html).

## What is in this repo

| Path | Purpose |
|---|---|
| `k8s/cluster.yaml` | eksctl cluster: `users-cluster-v3`, 2 x `t3.small` nodes |
| `k8s/users-api-deployment.yaml` | 2 Java pods, health checks on `/api/users` |
| `k8s/users-api-service.yaml` | ClusterIP `users-api-svc:8080` (inside cluster only) |
| `k8s/users-ui-deployment.yaml` | 2 nginx/React pods |
| `k8s/users-ui-service.yaml` | LoadBalancer on port 80 (public URL) |
| `scripts/deploy.ps1` | Builds, pushes and deploys everything end to end |
| `scripts/teardown.ps1` | Deletes the cluster so billing stops |
| `scripts/cfn-trust.json` | Trust policy for the CloudFormation role |
| `docs/architecture.html` | Architecture diagram |

## Prerequisites (Windows)

| Tool | Install |
|---|---|
| AWS CLI v2 | `irm https://awscli.amazonaws.com/v2/install.ps1 \| iex` |
| eksctl | `winget install eksctl.eksctl` |
| kubectl | `winget install Kubernetes.kubectl` |
| Docker Desktop | https://www.docker.com/products/docker-desktop/ |
| Git | https://git-scm.com/download/win |

The AWS project must be on the **paid plan** (EKS needs it).

## Run it from scratch

```powershell
# 1. Sign in (a browser opens; valid 12 hours)
aws configure set region ap-southeast-2 --profile ai-aws
aws login --region ap-southeast-2 --profile ai-aws
aws sts get-caller-identity --profile ai-aws

# 2. Get this repo
git clone https://github.com/ajit-ai-user/users-eks-deploy.git
cd users-eks-deploy

# 3. Deploy everything (about 25-30 min the first time)
.\scripts\deploy.ps1 -Profile ai-aws -Region ap-southeast-2
```

The script prints the public URL at the end. Wait 2-3 minutes for DNS.

### What each deploy step does

| Step | What it does | Time |
|---|---|---|
| 0 | Reads your account id and role from the sign-in | 5 s |
| 1 | Clones `users-api` and `users-ui` next to the scripts | 10 s |
| 2 | Creates ECR repos `users-api` and `users-ui` if missing | 5 s |
| 3 | Logs Docker into ECR | 5 s |
| 4 | Builds both images and pushes them to ECR | 3-5 min |
| 5 | Creates IAM role `eksctl-cfn-role` for CloudFormation if missing | 20 s |
| 6 | Creates the EKS control plane, VPC, subnets, NAT, gateway | 15-20 min |
| 7 | Gives your own role admin access to the cluster, sets kubectl | 15 s |
| 8 | Creates the 2 worker nodes | 5 min |
| 9 | Applies the 4 manifests and waits for pods | 1-2 min |
| 10 | Prints the load balancer URL | 5 s |

All steps skip work that already exists, so re-running is safe.

## Check it is working

```powershell
kubectl get pods            # 4 pods, all Running
kubectl get svc users-ui-svc   # EXTERNAL-IP is the public host
curl http://<EXTERNAL-IP>/api/users
```

## Update after a code change

```powershell
.\scripts\deploy.ps1 -Profile ai-aws
```

Steps 4 and 9 rebuild, push and restart the pods. The rest is skipped.

## Teardown (stop billing)

```powershell
.\scripts\teardown.ps1 -Profile ai-aws
```

This deletes the load balancer, nodes, VPC and cluster.

Still left after teardown, both cheap or free:
- ECR repos `users-api` and `users-ui`. Delete them in the ECR console.
- IAM role `eksctl-cfn-role`. Detach `AdministratorAccess`, then delete it in the IAM console.

## Cost (approx.)

| Item | Cost |
|---|---|
| EKS control plane | $0.10/hr |
| 2 x t3.small | ~$0.05/hr |
| NAT gateway + load balancer | ~$0.07/hr |

About $0.22/hr while running. Run teardown when done.

## Problems we hit and the fixes

| Problem | Cause | Fix (already in the scripts) |
|---|---|---|
| `The security token included in the request is invalid` from CloudFormation | CloudFormation could not reuse the `aws login` session | eksctl runs with `--cfn-role-arn` and its own role `eksctl-cfn-role` |
| `the server has asked for the client to provide credentials` | Cluster admin went to the CloudFormation role, not you | Step 7 adds an EKS access entry for your role (`role/managed/AccountFullAccessRole`) |
| `invalid principal` on access entry | Role has a path (`/managed/`) | Script reads the full role ARN with `aws iam get-role` |
| `t3.medium` not free-tier eligible | Free plan limits | Use paid plan; nodes are `t3.small` |
| React build `Cannot find module ajv/dist/compile/codegen` | react-scripts 5 with newer Node | `users-ui` uses Node 16, react-scripts 4.0.3, React 17 |
| `AlreadyExistsException` for a stack | An old failed stack kept the name | Delete the failed stack in CloudFormation, or rename the cluster in `k8s/cluster.yaml` |

## Security notes

- `eksctl-cfn-role` has `AdministratorAccess`. Remove it when you no longer deploy.
- The API is public through the load balancer. It serves sample data only.
- Never commit AWS keys or GitHub tokens to these repos.