using namespace System.Management.Automation.Host

param(
  [switch]$Verbose
)

$ErrorActionPreference = 'Stop'

$memberId = Read-Host 'Enter existing Member ID'
$addonProductsToAdd = @( 
  'Guest Pass'
  'Additional Gyms'
)
$addonsToRemove = @(
  
)

$cancellationReasonName = 'Unknown'

$tenant = 'dev'
$baseUrl = "https://tgg-$tenant.open-api.sandbox.perfectgym.com"

$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]

$today = [DateOnly]::FromDateTime([DateTime]::Today)
$crossStudioApiKey = $gymIds['CrossStudio'].apiKey

Write-Host "Getting customer..."

$customer = Invoke-RestMethod -Uri "$baseUrl/v1/cross-studio/customers/$memberId" -Method Get -Headers @{ 'x-api-key' = $crossStudioApiKey }

$apiKey = $gymIds[$customer.studioId.ToString()].apiKey

$accountBalanceResponse = Invoke-RestMethod -Method Get -Uri "$baseUrl/v1/customers/$memberId/account/balances" -Headers @{ 'x-api-key' = $apiKey }
$accountBalance = $accountBalanceResponse.accountBalance.amount

if ($accountBalance -lt 0) {
  Write-Error "Account balance (£$accountBalance) is negative!"
  exit
}

Write-Host "Getting contracts..."

$contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Method Get -Headers @{ 'x-api-key' = $apiKey }

$activeContracts = $contracts | Where-Object { $_.contractStatus -eq 'ACTIVE' }

if ($activeContracts.Count -eq 0) {
  Write-Error "No active contracts found!"
  exit
}

if ($activeContracts.Count -gt 1) {
  Write-Error "Multiple active contracts found!"
  exit
}

$contract = $activeContracts[0]
$nextBillingDate = [DateOnly]::Parse($contract.endDate).AddDays(1)

Write-Host "Getting available addons..."
$purchasableAddons = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$($contract.id)/self-service/additional-modules/purchasable" -Method Get -Headers @{ 'x-api-key' = $apiKey }
$visiblePurchasableAddons = $purchasableAddons | Where-Object { ($_.rateCodes | Where-Object { $_.name -eq 'API Browsable' }).Count -gt 0 }

Write-Host "Getting cancellation reasons..."
$cancellationReasons = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/self-service/contract-cancelation-reasons" -Method Get -Headers @{ 'x-api-key' = $apiKey }
$cancellationReason = $cancellationReasons | Where-Object { $_.cancelationReasonName -eq $cancellationReasonName }
if ($null -eq $cancellationReason) {
  Write-Error "Cancellation reason '$cancellationReasonName' not found!"
  exit
}

foreach ($addonToAdd in $addonProductsToAdd) {
  if (($visiblePurchasableAddons | Where-Object { ($_.rateCodes | Where-Object { $_.name -eq "Addon: $addonToAdd" }).Count -ge 1 }).Count -eq 0) {
    Write-Error "Addon '$addonToAdd' not found! Cannot add it."
    exit
  }
}

foreach ($addonToRemove in $addonsToRemove) {
  if (($contract.moduleContracts | Where-Object { ($_.rateCodes | Where-Object { $_.name -eq "Addon: $addonToRemove" }).Count -ge 1 }).Count -eq 0) {
    Write-Error "Existing addon '$addonToRemove' not found! Cannot remove it."
    exit
  }
}

$toAdd = @()
$toRemove = @()
$noChange = @()
$oldMonthlyTotal = 0.00
$newMonthlyTotal = 0.00
$todayPayment = 0.00

foreach ($addOn in $contract.moduleContracts) {
  if (($addOn.rateCodes | Where-Object { $_.name -like 'Addon:*' }).Count -eq 0) {
    continue
  }

  $oldMonthlyTotal += $addOn.price

  $addonName = ($addOn.rateCodes | Where-Object { $_.name -like 'Addon:*' } | Select-Object -First 1).name.Replace('Addon: ', '')

  if ($addonsToRemove -contains $addonName) {
    $toRemove += @{ id = $addOn.id; name = $addon.rateName; price = $addOn.price; cancellationDate = $nextBillingDate }
  }
  else {
    $noChange += @{ id = $addOn.id; name = $addon.rateName; price = $addOn.price; }
    $newMonthlyTotal += $addOn.price
  }
}

foreach ($purchasableAddon in $visiblePurchasableAddons) {
  $addonName = ($purchasableAddon.rateCodes | Where-Object { $_.name -like 'Addon:*' } | Select-Object -First 1).name.Replace('Addon: ', '')

  if (($addonProductsToAdd -notcontains $addonName)) {
    continue
  }

  $paymentFrequencies = $purchasableAddon.paymentFrequencies | Where-Object { $_.type -ne 'FREE' }

  if ($paymentFrequencies.Count -eq 0) {
    Write-Error "No payment frequencies found for addon $($purchasableAddon.name)!"
    exit
  }
  
  if ($paymentFrequencies.Count -gt 1) {
    Write-Error "Multiple payment frequencies found for addon $($purchasableAddon.name)!"
    exit
  }

  $paymentFrequency = $paymentFrequencies[0]

  $previewBody = ConvertTo-Json @{
    additionalModuleId = $purchasableAddon.id
    paymentFrequencyId = $paymentFrequency.id
    bookTrialPeriod    = $false
  }
  $previewResponse = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$($contract.id)/self-service/additional-modules/purchase/preview" -Method Post -Body $previewBody -ContentType 'application/json' -Headers @{ 'x-api-key' = $apiKey } -StatusCodeVariable "statusCode"
  if ($statusCode -ne 200) {
    Write-Error "Failed to preview addon $($purchasableAddon.name). Status code: $statusCode, Response: $($previewResponse | ConvertTo-Json -Compress)"
    exit
  }
  
  if ($Verbose) {
    Write-Host "Preview request for addon $($purchasableAddon.name):" -ForegroundColor DarkGray
    Write-Host "POST /v1/memberships/$($contract.id)/self-service/additional-modules/purchase/preview" -ForegroundColor DarkGray
    Write-Host $previewBody -ForegroundColor DarkGray
    Write-Host "Preview response for addon $($purchasableAddon.name):" -ForegroundColor DarkGray
    Write-Host (ConvertTo-Json $previewResponse -Depth 10) -ForegroundColor DarkGray
    Write-Host ""
  }

  if ($previewResponse.validationStatus -ne 'ADDITIONAL_MODULE_PURCHASABLE') {
    Write-Error "Addon $($purchasableAddon.name) validation failed: $($previewResponse.validationStatus)"
    exit
  }

  if ($previewResponse.dueNow.length -eq 0) {
    Write-Error "No due now amount found for addon $($purchasableAddon.name)!"
    exit
  }

  $proRata = 0.0

  foreach ($dueNowItem in $previewResponse.dueNow) {
    $proRata += $dueNowItem.amount.amount
  }

  $newAddon = @{ 
    id                 = $purchasableAddon.id
    name               = $purchasableAddon.name
    price              = $paymentFrequency.price.amount
    paymentFrequencyId = $paymentFrequency.id
    proRata            = $proRata
    startDate          = $today
    hasOnlineTrial     = $null -ne $purchasableAddon.trialPeriodConfig
  }

  $toAdd += $newAddon
  $newMonthlyTotal += $newAddon.price
  $todayPayment += $newAddon.proRata
}

$creditToUse = [Math]::Min($accountBalance, $todayPayment)
$todayPayment -= $creditToUse

# Print summary

Write-Host ""
Write-Host "-------------------------------------------"
Write-Host "Changes planned"
foreach ($addon in $addonProductsToAdd) {
  Write-Host "+ $addon" -ForegroundColor Green
}
foreach ($addon in $addonsToRemove) {
  Write-Host "- $addon" -ForegroundColor Red
}
Write-Host "-------------------------------------------"
Write-Host "Customer           : $($customer.firstName) $($customer.lastName) [$($customer.id)]"
Write-Host "Current Membership : $($contract.rateName) [$($contract.id)]"
Write-Host "-------------------------------------------"
Write-Host "Account Balance    : $($accountBalance.ToString("c"))"
Write-Host "Credit to Use      : $($creditToUse.ToString("c"))"
Write-Host "-------------------------------------------"

foreach ($addon in $noChange) {
  Write-Host "  $($addon.name) $($addon.price.ToString("c")) [$($addon.id)]" -ForegroundColor Gray
}
foreach ($addon in $toRemove) {
  Write-Host "- $($addon.name) $($addon.price.ToString("c")) [$($addon.id)]" -ForegroundColor Red
}
foreach ($addon in $toAdd) {
  Write-Host "+ $($addon.name) $($addon.price.ToString("c")) [$($addon.id)] | Prorata $($addon.proRata.ToString("c"))" -ForegroundColor Green
}

Write-Host "-------------------------------------------"

$monthlyTotalDiff = $newMonthlyTotal - $oldMonthlyTotal

Write-Host "Monthly Total:"
Write-Host "  Old :  $($oldMonthlyTotal.ToString("c"))"
Write-Host "  New :  $($newMonthlyTotal.ToString("c"))"
Write-Host "  Diff: " -NoNewLine
Write-Host $($monthlyTotalDiff.ToString("+£0.00;-£0.00; £0.00")) -ForegroundColor ( $monthlyTotalDiff -ge 0 ? 'Green' : 'Red' )

Write-Host "-------------------------------------------"

Write-Host "Today's Payment: $($todayPayment.ToString("c"))"

Write-Host "-------------------------------------------"

$choices = [ChoiceDescription[]] @(
  [ChoiceDescription]::new("&Yes (Change Addons)", "Add and remove addons"),
  [ChoiceDescription]::new("&No (Skip)", "Do nothing")
)

$choice = $host.UI.PromptForChoice('Change Addons', 'Do you want to change the addons?', $choices, 1)
if ($choice -eq 1) {
  Write-Host "Skipping"
  exit 0
}


foreach ($addon in $toAdd) {
  $body = [ordered]@{
    additionalModuleId = $addon.id
    paymentFrequencyId = $addon.paymentFrequencyId
    bookTrialPeriod    = $addon.hasOnlineTrial
  }

  Write-Host "Purchasing addon $($addon.name)..."

  if ($Verbose) {
    Write-Host ""
    Write-Host "# Purchase addon: $($addon.name)" -ForegroundColor DarkGray
    Write-Host "POST /v1/memberships/$($contract.id)/self-service/additional-modules/purchase" -ForegroundColor DarkGray
    Write-Host (ConvertTo-Json $body) -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "-------------------------------------------" -ForegroundColor DarkGray
  }

  $addResponse = Invoke-RestMethod -Method Post -Uri "$baseUrl/v1/memberships/$($contract.id)/self-service/additional-modules/purchase" -Body (ConvertTo-Json $body) -ContentType "application/json" -Headers @{ "x-api-key" = $apiKey }
  $addon.contractId = $addResponse.id
}

foreach ($addon in $toRemove) {
  $body = [ordered]@{
    cancelationDate     = $addon.cancellationDate.ToString("yyyy-MM-dd")
    cancelationReasonId = $cancellationReason.cancelationReasonId
  }

  Write-Host "Cancelling addon $($addon.name)..."

  if ($Verbose) {
    Write-Host ""
    Write-Host "# Cancel addon: $($addon.name)" -ForegroundColor DarkGray
    Write-Host "POST /v1/memberships/$($contract.id)/self-service/additional-module-contracts/$($addon.id)/ordinary-cancelation" -ForegroundColor DarkGray
    Write-Host (ConvertTo-Json $body) -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "-------------------------------------------" -ForegroundColor DarkGray
  }

  $cancelResponse = Invoke-RestMethod -Method Post -Uri "$baseUrl/v1/memberships/$($contract.id)/self-service/additional-module-contracts/$($addon.id)/ordinary-cancelation" -Body (ConvertTo-Json $body) -ContentType "application/json" -Headers @{ "x-api-key" = $apiKey }
}

if ($todayPayment -gt 0) {
  # Find debt claims for new addons
  # TODO: get transactions for new addons to find debt claims
  $debtClaimIds = @()

  $transactionsStartDate = [DateTime]::Today.ToString("yyyy-MM-dd")
  $transactionsEndDate = [DateTime]::Today.AddMonths(1).ToString("yyyy-MM-dd")
  $transactions = Invoke-RestMethod -Method Get -Uri "$baseUrl/v1/customers/$($memberId)/transactions?startDate=$transactionsStartDate&endDate=$transactionsEndDate" -Headers @{ "x-api-key" = $apiKey }

  foreach ($addon in $toAdd) {
    $matchingTransactions = $transactions.result | Where-Object { $_.chargeType -eq 'MODULE_FEE' -and $_.mainContractId -eq $contract.id -and $_.subContractId -eq $addon.contractId -and $_.dueDate -eq $today.ToString("yyyy-MM-dd") }

    if ($matchingTransactions.Count -eq 0) {
      Write-Error "No matching transactions found for addon $($addon.name) with pro-rata amount $($addon.proRata) due today."
      exit 1
    }

    if ($matchingTransactions.Count -gt 1) {
      Write-Error "Multiple matching transactions found for addon $($addon.name) with pro-rata amount $($addon.proRata) due today."
      exit 1
    }

    $debtClaimIds += $matchingTransactions[0].id
  }

  $paymentRequestBody = ConvertTo-Json @{
    amount                  = $todayPayment
    scope                   = 'ECOM'
    permittedPaymentChoices = @("CREDIT_CARD")
    referenceText           = 'TEST Addon Upfront Fee'
  }

  $sessionToken = Invoke-RestMethod -Uri "$baseUrl/v1/payments/user-session" -Method Post -Headers @{ 'X-Api-Key' = $apiKey } -Body $paymentRequestBody -ContentType 'application/json'
  Write-Host "  - Session Token: $($sessionToken.token)" -ForegroundColor Green
  Write-Host "    http://localhost:3000/payment-page.html?paymentSessionToken=$($sessionToken.token)" -ForegroundColor DarkGray
  $paymentRequestToken = Read-Host -Prompt "Enter payment request token"

  $body = [ordered]@{
    amount              = @{
      amount   = [Math]::Round($todayPayment, 2)
      currency = 'GBP'
    }
    paymentRequestToken = $paymentRequestToken
    debtClaimsId        = $debtClaimIds
  }

  Write-Host "Booking upfront payment for addons..."

  if ($Verbose) {
    Write-Host ""
    Write-Host "# Book upfront payment" -ForegroundColor DarkGray
    Write-Host "POST /v1/customers/$($memberId)/account/payment" -ForegroundColor DarkGray
    Write-Host (ConvertTo-Json $body) -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "-------------------------------------------"
  }

  $paymentResponse = Invoke-RestMethod -Method Post -Uri "$baseUrl/v1/customers/$($memberId)/account/payment" -Body (ConvertTo-Json $body) -ContentType "application/json" -Headers @{ "x-api-key" = $apiKey }
}
else {
  Write-Host "No upfront payment required." -ForegroundColor Yellow
}

Write-Host 'Done!'
