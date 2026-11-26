param(
  [Parameter(Mandatory = $true)]
  [string]$InputFile,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

$stripeApiKey = $env:STRIPE_API_KEY

if ([string]::IsNullOrEmpty($stripeApiKey)) {
  throw "STRIPE_API_KEY environment variable is not set."
}

if (-not (Test-Path $InputFile)) {
  throw "Input file not found: $InputFile"
}

Write-Host "Reading query results..."

if (!(Test-Path $InputFile)) {
  throw "Query results file not found: $InputFile"
}

$rows = Import-Csv -Path $InputFile
$total = $rows.Count
$tribe = 0
$errors = 0

Write-Host "  Mandates: $total"

$i = 0
foreach ($row in $rows) {
  $i++
  $progress = [Math]::Round($i / $total * 100, 0)
  Write-Progress -Activity "Removing mandates" -Status "$i of $total" -PercentComplete $progress

  $customerId = $row.customer_id
  $paymentId = $row.payment_method_id
  $isTest = $row.is_test_account -ieq "true"

  if ($isTest) {
    $tribe++
  }

  $customer = Invoke-RestMethod -Uri "https://api.stripe.com/v1/customers/$customerId" -Method GET -Headers @{
    Authorization    = "Bearer $stripeApiKey"
    'Stripe-Version' = "2026-08-12.preview"
  } -SkipHttpErrorCheck -StatusCodeVariable statusCode

  if ($statusCode -ne 200) {
    Write-Host "  * Error finding customer: $statusCode - $customerId - $paymentId" -ForegroundColor Red
    $errors++
    continue
  }

  if (![string]::IsNullOrEmpty($customer.metadata.CUSTOMER_ID)) {
    Write-Host "  * Customer has metadata CUSTOMER_ID: $customerId - $paymentId" -ForegroundColor Yellow
    continue
  }

  if (![string]::IsNullOrEmpty($customer.metadata.MemberId)) {
    Write-Host "  * Customer has metadata MemberId: $customerId - $paymentId" -ForegroundColor Yellow
    continue
  }

  if (![string]::IsNullOrEmpty($customer.metadata.old_id)) {
    Write-Host "  * Customer has metadata old_id: $customerId - $paymentId" -ForegroundColor Yellow
    continue
  }

  if (!$DryRun) {
    $result = Invoke-RestMethod -Uri "https://api.stripe.com/v1/payment_methods/$paymentId/detach" -Method Post -Headers @{
      Authorization     = "Bearer $stripeApiKey"
      'Stripe-Version'  = "2026-08-12.preview"
      'Idempotency-Key' = "orphaned-mandate-cleanup-$customerId-$paymentId"
    } -SkipHttpErrorCheck -StatusCodeVariable statusCode

    if ($statusCode -ne 200) {
      Write-Host "  * Error removing mandate: $statusCode - $customerId - $paymentId" -ForegroundColor Red
      $errors++
      continue
    }
  }
  else {
    Write-Host "  * Dry run: would remove mandate for $customerId - $paymentId" -ForegroundColor Cyan
  }
}

Write-Host "Complete!"

Write-Host ""
Write-Host "Summary:"
Write-Host " Errors: $errors"
Write-Host " Tribe: $tribe"
Write-Host " Total: $total"