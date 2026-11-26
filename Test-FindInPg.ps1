$ErrorActionPreference = 'Stop'

$inputFilename = "D:\temp\tgg\2026-08-21-stripe-enhanced.csv"
$outputFilename = "D:\temp\tgg\2026-08-21-stripe-enhanced-with-pgn.csv"

$apiKey = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)['prod']['CrossStudio'].apiKey

$rows = Import-Csv -Path $inputFilename

"stripe_customer_id,stripe_payment_method_id,email,name,payment_method_type,mandate_status,found_in_pgn" | Out-File -FilePath $outputFilename -Encoding utf8

$emails = @()
$emailsFoundInPgn = @()

foreach ($row in $rows) {
  $email = $row.email

  Write-Host "$email = " -NoNewline

  if ($emails -contains $email) {
    $foundInPgn = $emailsFoundInPgn -contains $email
    "$($row.stripe_customer_id),$($row.stripe_payment_method_id),`"$($row.email)`",`"$($row.name)`",$($row.payment_method_type),$($row.mandate_status),$foundInPgn" | Out-File -FilePath $outputFilename -Encoding utf8 -Append
    Write-Host "Already checked"
    continue
  }

  $results = Invoke-RestMethod -Uri "https://thegymgroup.open-api.perfectgym.com/v1/cross-studio/customers/search" -Method Post -Headers @{
    'X-Api-Key' = "$apiKey"
  } -ContentType 'application/json' -Body (ConvertTo-Json @{email = $email }) -SkipHttpErrorCheck -StatusCodeVariable statusCode

  if ($statusCode -ne 200) {
    Write-Host "Error: $statusCode"
    continue
  }

  $foundInPgn = $false
  if ($results.length -gt 0) {
    $foundInPgn = $true
    $emailsFoundInPgn += $email
  }

  $emails += $email
  
  Write-Host "$foundInPgn"
  "$($row.stripe_customer_id),$($row.stripe_payment_method_id),`"$($row.email)`",`"$($row.name)`",$($row.payment_method_type),$($row.mandate_status),$foundInPgn" | Out-File -FilePath $outputFilename -Encoding utf8 -Append

  #Write-Host (ConvertTo-Json $paymentMethod)
  #return
}