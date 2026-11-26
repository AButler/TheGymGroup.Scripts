param([switch]$Run)

$ErrorActionPreference = 'Stop'

$inputFilename = "C:\Users\anbutler\Downloads\Orphaned_Mandates__with_details_-2026-08-27-13-46-32 (3).csv"

$rows = Import-Csv -Path $inputFilename

$i = 0
$total = $rows.Count
$tribe = 0

foreach ($row in $rows) {
  $i++
  $progress = [Math]::Round($i / $total * 100, 0)
  Write-Progress -Activity "Processing Orphaned Mandates" -Status "$i of $total" -PercentComplete $progress

  $customerId = $row.customer_id
  $paymentId = $row.payment_method_id
  $name = $row.name
  $email = $row.email

  if ($email -ieq "paulinna211@gmail.com") {
    $tribe++
  }

  Write-Host "[$progress%] $name - $email [$customerId] [$paymentId]"

  if ($Run) {
    $result = Invoke-RestMethod -Uri "https://api.stripe.com/v1/payment_methods/$paymentId/detach" -Method Post -Headers @{
      Authorization     = "Bearer $env:STRIPE_API_KEY"
      'Stripe-Version'  = "2026-08-12.preview"
      'Idempotency-Key' = "orphaned-mandate-cleanup-$customerId-$paymentId"
    } -SkipHttpErrorCheck -StatusCodeVariable statusCode

    if ($statusCode -ne 200) {
      Write-Host "  * Error: $statusCode" -ForegroundColor Red
      continue
    }

    Write-Host "  * Removed" -ForegroundColor Green
  }
  else {
    Write-Host "  * Dry run, not actually removing" -ForegroundColor Yellow
  }
}

Write-Host ""
Write-Host "Summary:"
Write-Host " Tribe: $tribe"
Write-Host " Total: $total"