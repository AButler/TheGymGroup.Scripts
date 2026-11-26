param([switch]$Verbose)

$ErrorActionPreference = "Stop"

$memberId = Read-Host 'Enter existing Member ID'

if ([string]::IsNullOrEmpty($memberId)) {
  exit 1
}

$tenant = 'dev'
$baseUrl = "https://tgg-$tenant.open-api.sandbox.perfectgym.com"

$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]

$crossStudioApiKey = $gymIds['CrossStudio'].apiKey

$member = Invoke-RestMethod -Uri "$baseUrl/v1/cross-studio/customers/$memberId" -Headers @{ "x-api-key" = $crossStudioApiKey }

Write-Host "Member: [$($member.id)] $($member.firstName) $($member.lastName)"

$memberHomeGym = $gymIds[$member.studioId.ToString()]

Write-Host "Home Gym: [$($member.studioId)] $($memberHomeGym.name)"

$apiKey = $memberHomeGym.apiKey

$contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Headers @{ "x-api-key" = $apiKey }

$primaryContract = $contracts | Where-Object { $_.contractStatus -eq 'ACTIVE' } | Select-Object -First 1

Write-Host "Primary Contract: [$($primaryContract.id)] $($primaryContract.rateName) - $($primaryContract.startDate)-$($primaryContract.endDate)"

Write-Host "----------"

$billingDay = Read-Host 'Enter new billing day (1-28)'

if (-not [int]::TryParse($billingDay, [ref]$null) -or $billingDay -lt 1 -or $billingDay -gt 31) {
  Write-Host "Invalid billing day"
  exit 1
}

$body = @{
  targetDueDay = [int]$billingDay
} | ConvertTo-Json

if ($Verbose) {
  Write-Host "POST /v1/memberships/$($primaryContract.id)/self-service/due-date/preview" -ForegroundColor DarkGray
  Write-Host "Request Body:" -ForegroundColor DarkGray
  Write-Host "$body" -ForegroundColor DarkGray
}

$previewResponse = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$($primaryContract.id)/self-service/due-date/preview" -Method Post -Headers @{ "x-api-key" = $apiKey } -Body $body

if ($Verbose) {
  Write-Host "Response Body:" -ForegroundColor DarkGray
  Write-Host "$($previewResponse | ConvertTo-Json -Depth 10)" -ForegroundColor DarkGray
}