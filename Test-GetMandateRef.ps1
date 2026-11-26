$ErrorActionPreference = 'Stop'

$inputFilename = "D:\temp\tgg\2026-08-21-stripe-enhanced.csv"
$processedFilename = "D:\temp\tgg\2026-08-21-stripe-enhanced-with-pgn-filtered.csv"
$outputFilename = "D:\temp\tgg\2026-08-21-stripe-enhanced-with-pgn-filter-and-mandate.csv"

"stripe_customer_id,stripe_payment_method_id,email,name,payment_method_type,sortCode,accountNumber,mandate_status,mandate_ref,found_in_pgn" | Out-File -FilePath $outputFilename -Encoding utf8

$cancelledPaymentMethods = @()

foreach ($row in (Import-Csv -Path $processedFilename)) {
  if ($row.found_in_pgn -eq $false) {
    $cancelledPaymentMethods += $row.stripe_payment_method_id
  }
}

foreach ($row in (Import-Csv -Path $inputFilename)) {
  $paymentMethodId = $row.stripe_payment_method_id
  $customerId = $row.stripe_customer_id
  $name = $row.name
  
  Write-Host "$name [$customerId] [$paymentMethodId]"

  $paymentMethod = Invoke-RestMethod -Uri "https://api.stripe.com/v1/payment_methods/$paymentMethodId" -Method Get -Headers @{
    Authorization    = "Bearer $env:STRIPE_API_KEY"
    'Stripe-Version' = "2026-08-12.preview"
  } -SkipHttpErrorCheck -StatusCodeVariable statusCode

  if ($statusCode -ne 200) {
    Write-Host "Error: $statusCode"
    continue
  }

  $sortCode = $paymentMethod.bacs_debit.sort_code
  $accountNumber = $paymentMethod.bacs_debit.last4

  $hasBeenCancelled = $cancelledPaymentMethods -contains $row.stripe_payment_method_id
  
  $mandateStatus = $hasBeenCancelled ? "inactive" : "active"
  
  $mandate = Invoke-RestMethod -Uri "https://api.stripe.com/v1/mandates?payment_method=$paymentMethodId&status=$mandateStatus" -Method Get -Headers @{
    Authorization    = "Bearer $env:STRIPE_API_KEY"
    'Stripe-Version' = "2026-08-12.preview"
  } -SkipHttpErrorCheck -StatusCodeVariable statusCode

  if ($statusCode -ne 200) {
    Write-Host "Error: $statusCode"
    continue
  }
  $mandateRef = $mandate.data[0].payment_method_details.bacs_debit.reference
  
  if ($null -eq $mandateRef) {
    $mandateStatus = ($mandateStatus -eq "active") ? "inactive" : "active"
  
    $mandate = Invoke-RestMethod -Uri "https://api.stripe.com/v1/mandates?payment_method=$paymentMethodId&status=$mandateStatus" -Method Get -Headers @{
      Authorization    = "Bearer $env:STRIPE_API_KEY"
      'Stripe-Version' = "2026-08-12.preview"
    } -SkipHttpErrorCheck -StatusCodeVariable statusCode

    $mandateRef = $mandate.data[0].payment_method_details.bacs_debit.reference
  }

  if ($null -eq $mandateRef) {
    Write-Host "No mandate found for payment method $paymentMethodId" -ForegroundColor Red
    continue
  }

  "$($row.stripe_customer_id),$($row.stripe_payment_method_id),`"$($row.email)`",`"$($row.name)`",$($row.payment_method_type),$sortCode,$accountNumber,$($row.mandate_status),$mandateRef,$($hasBeenCancelled)" | Out-File -FilePath $outputFilename -Encoding utf8 -Append
}