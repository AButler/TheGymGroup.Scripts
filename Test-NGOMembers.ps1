$ErrorActionPreference = "Stop"

$rows = Import-Csv -Path "D:\temp\tgg\ngo-members-ancoat.csv"
$outputFilename = "D:\temp\tgg\ngo-members-ancoat-nopins.csv"

$baseUrl = "https://thegymgroup.open-api.perfectgym.com"
$tenant = 'prod'
$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]
$crossStudioApiKey = $gymIds['CrossStudio'].apiKey

"MemberId,FirstName,LastName,Email,StudioId,Json" | Out-File -FilePath $outputFilename -Encoding UTF8

foreach ($row in $rows) {
  $memberNumber = $row.MemberNumber
  Write-Host "* $memberNumber"

  $member = Invoke-RestMethod -Uri "$baseUrl/v1/cross-studio/customers/by?customerNumber=$memberNumber" -Method Get -Headers @{ 'x-api-key' = $crossStudioApiKey }
  $memberId = $member.id

  $pin = $member.accessMediums | Where-Object { $_.type -eq 'PIN' } | Select-Object -ExpandProperty value -First 1
  if (![string]::IsNullOrEmpty($pin)) {
    Write-Host "  PIN: $pin" -ForegroundColor Green
    continue
  }

  Write-Host "  No PIN found" -ForegroundColor Yellow

  $apiKey = $gymIds["$($member.StudioId)"].apiKey

  $contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Method Get -Headers @{ 'x-api-key' = $apiKey }

  $json = "";

  if ($contracts.Count -eq 0) {
    Write-Host "  No contracts found" -ForegroundColor Yellow
  }
  elseif ($contracts.Count -gt 1) {
    Write-Host "  Multiple contracts found" -ForegroundColor Red
  }
  else {
    $contract = $contracts[0]
    $json = ConvertTo-Json @{
      studioId = "1210199160"
      entityId = "$memberId"
      uuid     = [guid]::NewGuid().ToString()
      payload  = @{
        timestamp = [DateTime]::Parse($contract.createdDate)
        type      = "CONTRACT_CREATED"
        content   = @{
          contractId = $contract.id
        }
      }
    } -Compress
  }

  $escapedJson = $json -replace '"', '""'
  "$memberId,$($member.firstName),$($member.lastName),$($member.email),$($member.StudioId),""$escapedJson""" | Out-File -FilePath $outputFilename -Encoding UTF8 -Append
    
  
    
  
}