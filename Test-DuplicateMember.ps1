$ErrorActionPreference = 'Stop'

$memberId = $null

$tenant = 'dev'
$baseUrl = "https://tgg-$tenant.open-api.sandbox.perfectgym.com"
$webBaseUrl = $baseUrl -replace '.open-api.', '.web.'

$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]

$apiKey1 = $gymIds['Default'].apiKey

Write-Host 'Creating member...'

$randomNumber = Get-Random -Maximum 1000000

$createMemberRequestBody = ConvertTo-Json @{
  firstName   = 'Test'
  lastName    = "User$randomNumber"
  email       = "andrew.butler+$randomNumber@thegymgroup.com"
  phone       = '01234567890'
  dateOfBirth = '2000-01-01'
  street      = '1 Test Street'
  city        = 'Test City'
  zipCode     = 'TE5 7ST'
  countryCode = 'GB'
  language    = @{ languageCode = 'en'; countryCode = 'GB' }
}

$createMemberResponse = Invoke-RestMethod -Uri "$baseUrl/v1/customers/create" -Method Post -Headers @{ 'x-api-key' = $apiKey1 } -Body $createMemberRequestBody -ContentType 'application/json'
$memberId = $createMemberResponse.customerId

Write-Host "$webBaseUrl/#/customermanagement/$memberId/overview" -ForegroundColor DarkGray

$apiKey2 = $gymIds['1210133180'].apiKey

Start-Sleep -Seconds 1

$createMemberResponse = Invoke-RestMethod -Uri "$baseUrl/v1/customers/create" -Method Post -Headers @{ 'x-api-key' = $apiKey1 } -Body $createMemberRequestBody -ContentType 'application/json'
$memberId = $createMemberResponse.customerId

Write-Host "$webBaseUrl/#/customermanagement/$memberId/overview" -ForegroundColor DarkGray