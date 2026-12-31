[CmdletBinding()]
param(
    [string]$Region = "ap-south-1",
    [Parameter(Mandatory = $true)][string]$Tag,
    [string]$Repository = "fictional-bank",
    [switch]$Push
)

# Builds the green (AgentCore, arm64), blue (EKS, amd64) and capability (EKS, amd64) images into one ECR repo.
# Without -Push the images are loaded into the local Docker daemon only.
$ErrorActionPreference = "Stop"
$appsDir = $PSScriptRoot
$greenAgents = @("accounts-agent", "transaction-agent", "service-agent", "coordinator")
$blueServices = @("ui", "api", "pii-redaction", "authorisation")
$capabilityServices = @("balance-enquiry", "transaction-details", "statement-request", "change-of-address", "cheque-book-request", "kyc-update")

$accountId = aws sts get-caller-identity --query Account --output text
if ($LASTEXITCODE -ne 0) { throw "aws sts get-caller-identity failed" }
$registry = "$accountId.dkr.ecr.$Region.amazonaws.com"

if ($Push) {
    aws ecr get-login-password --region $Region | docker login --username AWS --password-stdin $registry
    if ($LASTEXITCODE -ne 0) { throw "ECR login failed" }
}

$outputArg = if ($Push) { "--push" } else { "--load" }

foreach ($agent in $greenAgents) {
    $image = "$registry/${Repository}:green-$agent-$Tag"
    Write-Host "Building $image (linux/arm64)"
    docker buildx build --platform linux/arm64 --build-arg "AGENT=$agent" `
        -f "$appsDir\green\Dockerfile" -t $image $outputArg "$appsDir\green"
    if ($LASTEXITCODE -ne 0) { throw "Build failed for $agent" }
}

foreach ($svc in $blueServices) {
    $image = "$registry/${Repository}:blue-$svc-$Tag"
    Write-Host "Building $image (linux/amd64)"
    docker buildx build --platform linux/amd64 --build-arg "SERVICE=$svc" `
        -f "$appsDir\blue\Dockerfile" -t $image $outputArg $appsDir
    if ($LASTEXITCODE -ne 0) { throw "Build failed for $svc" }
}

foreach ($svc in $capabilityServices) {
    $image = "$registry/${Repository}:cap-$svc-$Tag"
    Write-Host "Building $image (linux/amd64)"
    docker buildx build --platform linux/amd64 --build-arg "SERVICE=$svc" `
        -f "$appsDir\capability\Dockerfile" -t $image $outputArg $appsDir
    if ($LASTEXITCODE -ne 0) { throw "Build failed for $svc" }
}
