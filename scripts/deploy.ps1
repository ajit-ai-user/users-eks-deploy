# deploy.ps1 - build, push and deploy users-api + users-ui to EKS from scratch.
# Usage:  .\scripts\deploy.ps1 -Profile ai-aws -Region ap-southeast-2
param(
  [string]$Profile = "ai-aws",
  [string]$Region  = "ap-southeast-2",
  [string]$Cluster = "users-cluster-v3",
  [string]$GitUser = "ajit-ai-user"
)
$ErrorActionPreference = "Continue"   # native CLIs report errors via exit codes
$Root = Split-Path $PSScriptRoot -Parent
Set-Location $Root

function Step($n, $t) { Write-Host "`n=== Step $n : $t ===" -ForegroundColor Cyan }

Step 0 "Check AWS sign-in"
$Account = aws sts get-caller-identity --profile $Profile --query Account --output text
$MyRole  = aws sts get-caller-identity --profile $Profile --query Arn --output text
$RoleName = ($MyRole -split "/")[1]
$MyRoleArn = aws iam get-role --role-name $RoleName --profile $Profile --query Role.Arn --output text
$ECR = "$Account.dkr.ecr.$Region.amazonaws.com"
Write-Host "Account $Account  Role $MyRoleArn"

Step 1 "Get app source"
foreach ($app in "users-api","users-ui") {
  if (!(Test-Path $app)) { git clone "https://github.com/$GitUser/$app.git" }
}

Step 2 "Create ECR repos (skips if they exist)"
foreach ($app in "users-api","users-ui") {
  aws ecr describe-repositories --repository-names $app --region $Region --profile $Profile 2>$null | Out-Null
  if ($LASTEXITCODE -ne 0) { aws ecr create-repository --repository-name $app --region $Region --profile $Profile | Out-Null }
}

Step 3 "Docker login to ECR"
aws ecr get-login-password --region $Region --profile $Profile | docker login --username AWS --password-stdin $ECR

Step 4 "Build and push images"
foreach ($app in "users-api","users-ui") {
  docker build -t $app ".\$app"
  docker tag "${app}:latest" "$ECR/${app}:latest"
  docker push "$ECR/${app}:latest"
}

Step 5 "Create CloudFormation role (skips if it exists)"
$CfnRole = "arn:aws:iam::${Account}:role/eksctl-cfn-role"
aws iam get-role --role-name eksctl-cfn-role --profile $Profile 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
  aws iam create-role --role-name eksctl-cfn-role --assume-role-policy-document file://scripts/cfn-trust.json --profile $Profile | Out-Null
  aws iam attach-role-policy --role-name eksctl-cfn-role --policy-arn arn:aws:iam::aws:policy/AdministratorAccess --profile $Profile
  Start-Sleep 15
}

Step 6 "Create EKS cluster + nodes (15-20 min, skips if it exists)"
aws eks describe-cluster --name $Cluster --region $Region --profile $Profile 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
  eksctl create cluster -f k8s\cluster.yaml --profile $Profile --cfn-role-arn $CfnRole --without-nodegroup
}

Step 7 "Give your role admin access to the cluster"
aws eks create-access-entry --cluster-name $Cluster --principal-arn $MyRoleArn --region $Region --profile $Profile 2>$null | Out-Null
aws eks associate-access-policy --cluster-name $Cluster --principal-arn $MyRoleArn --policy-arn arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy --access-scope type=cluster --region $Region --profile $Profile | Out-Null
aws eks update-kubeconfig --name $Cluster --region $Region --profile $Profile

Step 8 "Create worker nodes (skips if they exist)"
$ng = aws eks list-nodegroups --cluster-name $Cluster --region $Region --profile $Profile --query "length(nodegroups)" --output text
$ec2ng = aws cloudformation describe-stacks --stack-name "eksctl-$Cluster-nodegroup-workers" --region $Region --profile $Profile 2>$null
if ($ng -eq "0" -and -not $ec2ng) {
  eksctl create nodegroup --config-file k8s\cluster.yaml --profile $Profile --cfn-role-arn $CfnRole
}

Step 9 "Deploy apps"
$tmp = Join-Path $env:TEMP "users-k8s"; New-Item -ItemType Directory -Force $tmp | Out-Null
Get-ChildItem k8s\users-*.yaml | ForEach-Object {
  (Get-Content $_.FullName -Raw) -replace "812132984730\.dkr\.ecr\.ap-southeast-2", "$Account.dkr.ecr.$Region" | Set-Content (Join-Path $tmp $_.Name)
}
kubectl apply -f $tmp
kubectl rollout restart deployment/users-api deployment/users-ui
kubectl rollout status deployment/users-api --timeout=300s
kubectl rollout status deployment/users-ui  --timeout=180s

Step 10 "Public URL"
$h = kubectl get svc users-ui-svc -o jsonpath="{.status.loadBalancer.ingress[0].hostname}"
Write-Host "`nOpen: http://$h   (wait 2-3 min for DNS)" -ForegroundColor Green