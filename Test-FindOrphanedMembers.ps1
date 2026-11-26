$ErrorActionPreference = "Stop"

$outputFile = "D:\temp\tgg\orphaned-members.csv"

$page = ""
$epoch = [DateTime]"1970-01-01 00:00:00Z"
$startDate = [DateTime]"2026-07-01 00:00:00Z"
$today = [DateTime]::Today.ToUniversalTime()
$endTimestamp = [Math]::Floor(($today - $epoch).TotalSeconds)
$startTimestamp = [Math]::Floor(($startDate - $epoch).TotalSeconds)

#  * Created before today
#  * Created after start date
#  * No CUSTOMER_ID metadata (created in PerfectGym)
#  * No MemberId metadata (migrated members)
#  * No old_id metadata (migrated members)
$queryParams = @{
  limit = 100
  query = "created<$($endTimestamp) and created>$($startTimestamp) and metadata[`"CUSTOMER_ID`"]:null and metadata[`"MemberId`"]:null and metadata[`"old_id`"]:null"
}

$queryString = ($queryParams.GetEnumerator() | ForEach-Object { "$($_.Key)=$([uri]::EscapeDataString($_.Value))" }) -join "&"

$searchUrl = "https://api.stripe.com/v1/customers/search?$queryString"

"CustomerId,CustomerName,CreatedDate,PaymentMethodId" | Out-File -FilePath $outputFile -Encoding utf8

do {
  $url = $searchUrl + $page
  
  $customers = Invoke-RestMethod -Uri $url -Method Get -Headers @{
    Authorization    = "Bearer $env:STRIPE_API_KEY"
    'Stripe-Version' = "2026-08-12.preview"
  } -SkipHttpErrorCheck -StatusCodeVariable statusCode

  if ($statusCode -ne 200) {
    Write-Host "Error: $statusCode"
    return
  }

  foreach ($customer in $customers.data) {
    $customerId = $customer.id
    $customerName = $customer.name
    $created = Get-Date -UnixTimeSeconds $customer.created

    Write-Host "[$customerId] $customerName"

    $paymentMethods = Invoke-RestMethod -Uri "https://api.stripe.com/v1/customers/$customerId/payment_methods?type=bacs_debit" -Method Get -Headers @{
      Authorization    = "Bearer $env:STRIPE_API_KEY"
      'Stripe-Version' = "2026-08-12.preview"
    } -SkipHttpErrorCheck -StatusCodeVariable statusCode

    if ($statusCode -ne 200) {
      Write-Host "  * Error: $statusCode" -ForegroundColor Red
      continue
    }

    if ($paymentMethods.data.Count -eq 0) {
      Write-Host "  * No direct debits" -ForegroundColor DarkGray
      continue
    }

    foreach ($paymentMethod in $paymentMethods.data) {
      $paymentMethodId = $paymentMethod.id
      Write-Host "  * Payment Method: $paymentMethodId"
      "$customerId,`"$customerName`",$($created.ToString("o")),$paymentMethodId" | Out-File -FilePath $outputFile -Encoding utf8 -Append
    }
  }

  $page = $customers.has_more ? "&page=$($customers.next_page)" : ""
} while ($page.length -gt 0)