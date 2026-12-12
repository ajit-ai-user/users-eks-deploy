# teardown.ps1 - delete the cluster so billing stops.
# Usage:  .\scripts\teardown.ps1 -Profile ai-aws
# ECR images and the eksctl-cfn-role IAM role are kept; see README "Teardown" to remove them.
param(
  [string]$Profile = "ai-aws",
  [string]$Region  = "ap-southeast-2",
  [string]$Cluster = "users-cluster-v3"
)
$ErrorActionPreference = "Continue"
Write-Host "Deleting app services first so the load balancer is removed..."
aws eks update-kubeconfig --name $Cluster --region $Region --profile $Profile
kubectl delete svc users-ui-svc users-api-svc --ignore-not-found
Write-Host "Deleting cluster $Cluster (10-15 min)..."
eksctl delete cluster --name $Cluster --region $Region --profile $Profile --wait
Write-Host "Done. Cluster deleted."