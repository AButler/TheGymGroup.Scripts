param(
  [ValidateSet('sandbox', 'production')]
  [string]$Environment = 'sandbox',
  [string]$Tenant
)

$ErrorActionPreference = 'Stop'

$baseUrl = $Environment -eq 'sandbox' ? 'https://developer.sandbox.sportalliance.com/api' : 'https://developer.sportalliance.com/api'
$clientId = [Environment]::GetEnvironmentVariable("PG_DEVPORTAL_$($Environment.ToUpper())_CLIENT_ID")
$clientSecret = [Environment]::GetEnvironmentVariable("PG_DEVPORTAL_$($Environment.ToUpper())_CLIENT_SECRET")

if ([string]::IsNullOrEmpty($clientId)) {
  throw "Client ID for environment '$Environment' is not set."
}
if ([string]::IsNullOrEmpty($clientSecret)) {
  throw "Client Secret for environment '$Environment' is not set."
}
if ($Environment -eq 'sandbox' -and [string]::IsNullOrEmpty($Tenant)) {
  throw "Tenant is not set. (Required for sandbox environment)"
}

$hasTenant = $Environment -eq 'sandbox' -and -not [string]::IsNullOrEmpty($Tenant)
$appName = "The Gym Group"

Write-Host "Getting access token..."

$tokenResponse = Invoke-RestMethod -Method Post -Uri "$baseUrl/oauth/token" -ContentType "application/x-www-form-urlencoded" -Body @{
  grant_type    = "client_credentials"
  client_id     = $clientId
  client_secret = $clientSecret
}

$accessToken = $tokenResponse.access_token

Write-Host "Getting integrations..."

$headers = @{
  Authorization = "Bearer $accessToken"
}

$offset = 0
do {
  $integrations = Invoke-RestMethod -Method Get -Uri "$baseUrl/v1/integrations?offset=$offset&sliceSize=100" -Headers $headers

  foreach ($integration in $integrations.result) {
    if ($hasTenant -and $integration.tenantName -ne $Tenant) {
      continue
    }
    if ($integration.applicationName -ne $appName) {
      continue
    }

    Write-Host "  [$($integration.studioId)] $($integration.studioName)"
    # $apiKey = $integration.apiKey
    # $webhookApiKey = $integration.webhookApiKey
  }
  
  $offset = $integrations.offset
} while ($integrations.hasNext)


Write-Host "Integrations retrieved successfully."