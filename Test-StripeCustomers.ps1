$ErrorActionPreference = 'Stop'

$pgFilename = "D:\temp\tgg\2026-08-21-stripe-bacs-daily-mandate-cleanup-payment-and-customer-ids.csv"
$outputFilename = "D:\temp\tgg\2026-08-21-stripe-enhanced.csv"

$rows = Import-Csv -Path $pgFilename

"stripe_customer_id,stripe_payment_method_id,email,name,payment_method_type,mandate_status" | Out-File -FilePath $outputFilename -Encoding utf8

foreach ($row in $rows) {
  $customerId = $row.stripe_customer_id
  $paymentId = $row.stripe_payment_method_id

  #Write-Host "Processing Customer ID: $customerId, Payment ID: $paymentId"

  Write-Host "$customerId = " -NoNewline

  $paymentMethod = Invoke-RestMethod -Uri "https://api.stripe.com/v1/customers/$customerId/payment_methods/$paymentId" -Method Get -Headers @{
    Authorization    = "Bearer $env:STRIPE_API_KEY"
    'Stripe-Version' = "2026-08-12.preview"
  } -SkipHttpErrorCheck -StatusCodeVariable statusCode

  if ($statusCode -ne 200) {
    Write-Host "Error: $statusCode"
    continue
  }

  $email = $paymentMethod.billing_details.email
  $name = $paymentMethod.billing_details.name

  Write-Host "$name ($email) [$($paymentMethod.type)] [Mandate = $($paymentMethod.latest_active_mandate.status)]"
  "$customerId,$paymentId,`"$email`",`"$name`",$($paymentMethod.type),$($paymentMethod.latest_active_mandate.status)" | Out-File -FilePath $outputFilename -Encoding utf8 -Append

  #Write-Host (ConvertTo-Json $paymentMethod)
  #return
}