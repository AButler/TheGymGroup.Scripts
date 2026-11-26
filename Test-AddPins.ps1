$ErrorActionPreference = "Stop"

$rows = Import-Csv -Path "D:\temp\tgg\PinIntoPGN.csv"

$baseUrl = "https://thegymgroup.open-api.perfectgym.com"
$tenant = 'prod'
$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]
$crossStudioApiKey = $gymIds['CrossStudio'].apiKey

foreach ($row in $rows) {
  $memberId = $row.MemberId
  $pin = $row.Pin

  Write-Host "Member ID: $memberId"

  $member = Invoke-RestMethod -Uri "$baseUrl/v1/cross-studio/customers/$memberId" -Method Get -Headers @{ 'x-api-key' = $crossStudioApiKey }

  $existingPin = $member.accessMediums | Where-Object { $_.type -eq 'PIN' } | Select-Object -ExpandProperty value -First 1

  if ($null -eq $existingPin) {
    $body = ConvertTo-Json @{
      type  = 'PIN'
      value = $pin
    }

    $apiKey = $gymIds[$member.studioId.ToString()].apiKey

    Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/access-mediums" -Method Post -Headers @{ 'x-api-key' = $apiKey } -Body $body -ContentType 'application/json' | Out-Null
    Write-Host "  * Added pin" -ForegroundColor Green
  }
  else {
    Write-Host "  * Already has a PIN." -ForegroundColor Yellow
  }
}