using namespace System.Management.Automation.Host

param(
  [switch]$Verbose
)

$ErrorActionPreference = 'Stop'

$memberId = Read-Host 'Enter existing Member ID'

if ([string]::IsNullOrEmpty($memberId)) {
  exit 1
}
$tenant = 'dev'
$baseUrl = "https://tgg-$tenant.open-api.sandbox.perfectgym.com"

$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]


$crossStudioApiKey = $gymIds["CrossStudio"].apiKey

$member = Invoke-RestMethod -Uri "$baseUrl/v1/cross-studio/customers/$memberId" -Headers @{ "x-api-key" = $crossStudioApiKey }

Write-Host "Member: [$($member.id)] $($member.firstName) $($member.lastName)"

$memberHomeGym = $gymIds[$member.studioId.ToString()]

Write-Host "Home Gym: [$($member.studioId)] $($memberHomeGym.name)"

$apiKey = $memberHomeGym.apiKey

$contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Headers @{ "x-api-key" = $apiKey }

$primaryContract = $contracts | Where-Object { $_.contractStatus -eq 'ACTIVE' } | Select-Object -First 1
$currentTier = ($primaryContract.rateCodes | Where-Object { $_.name -like 'Tier: *' } | Select-Object -First 1).name

Write-Host "Primary Contract: [$($primaryContract.id)] $($primaryContract.rateName) [$currentTier] - $($primaryContract.price.ToString("C")) - $($primaryContract.startDate) - $($primaryContract.endDate)"

$switchOptions = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$memberId/membership-switch/configs" -Headers @{ "x-api-key" = $apiKey }

$switchOption = $switchOptions | Where-Object { $_.name -like '* Change Membership' } | Select-Object -First 1

$switchConfig = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$memberId/membership-switch/configs/$($switchOption.id)" -Headers @{ "x-api-key" = $apiKey }

$destinations = @()

foreach ($offer in $switchConfig.destinationMembershipOffers) {
  foreach ($term in $offer.terms) {
    if ($term.term.value -eq $primaryContract.term.periodValue -and $term.term.unit -eq $primaryContract.term.periodUnit) {
      $destinationTier = ($offer.rateCodes | Where-Object { $_.name -like 'Tier: *' } | Select-Object -First 1).name

      $destinations += @{
        offerId    = $offer.id
        termId     = $term.id
        name       = $offer.name
        tier       = $destinationTier
        price      = $term.paymentFrequency.price.amount
        adminFeeId = ($term.optionalModules | Where-Object { $_.name -eq 'Admin Fee' } | Select-Object -First 1).id
      }
    }
  }
}

if ($destinations.count -eq 0) {
  Write-Host "No switch destinations found for member's current contract."
  exit 1
}

$destination = $destinations | Select-Object -First 1
if ($destinations.count -gt 1) {
  $choices = [ChoiceDescription[]] @()

  $i = 1
  foreach ($destination in $destinations) {
    $choices += [ChoiceDescription]::new("&$i. [$($destination.termId)] $($destination.name) - $($destination.price.ToString("C")) [$($destination.tier)]")
    $i++
  }

  $choice = $host.UI.PromptForChoice('Member', 'Select upgrade/downgrade offer?', $choices, 0)

  $destination = $destinations[$choice]
}

Write-Host "Switching to offer [$($destination.termId)] $($destination.name) [$($destination.tier)]..."

$previewBody = @{
  configId                  = $($switchOption.id)
  membershipOfferTermId     = $destination.termId
  sourceContractId          = $primaryContract.id
  startDate                 = (Get-Date).ToString('yyyy-MM-dd')
  selectedOptionalModuleIds = @()
  offsetReleasedPayments    = $true
}

if ($primaryContract.price -gt $destination.price) {
  Write-Host "This is a downgrade since the destination price ($($destination.price.ToString("C"))) is lower than the current price ($($primaryContract.price.ToString("C")))."
  $previewBody.selectedOptionalModuleIds += $destination.adminFeeId
}

if ($Verbose) {
  Write-Host "Preview Body:" -ForegroundColor DarkGray
  Write-Host "  POST /v1/memberships/$memberId/membership-switch/preview" -ForegroundColor DarkGray
  Write-Host (ConvertTo-Json $previewBody -Depth 10) -ForegroundColor DarkGray
}

$previewResponse = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$memberId/membership-switch/preview" -Method Post -Headers @{ 'x-api-key' = $apiKey } -Body (ConvertTo-Json $previewBody) -ContentType 'application/json'

if ($Verbose) {
  Write-Host "Preview Response:" -ForegroundColor DarkGray
  Write-Host (ConvertTo-Json $previewResponse -Depth 10) -ForegroundColor DarkGray
}

$dueOnSigningAmount = $previewResponse.paymentPreview.dueOnSigningAmount.amount

Write-Host "Payment Schedule:"
foreach ($payment in $previewResponse.paymentPreview.paymentSchedule) {
  Write-Host "  [$($payment.dueDate)] $($payment.amount.amount.ToString("C")) - $($payment.description) [$($payment.type)]"
}

if ($previewResponse.accountBalanceBeforeUpdate.amount -lt 0) {
  Write-Error "Account has outstanding debt of $($debt.ToString("C")) before unfreeze. Please ask the member to clear their debt before attempting unfreeze."
  exit 1
}

$transactionCost = [decimal]$previewResponse.accountBalanceBeforeUpdate.amount - [decimal]$previewResponse.accountBalanceAfterUpdate.amount

$dueToday = [Math]::Max(0.0, - ([decimal]$previewResponse.accountBalanceAfterUpdate.amount))
#$dueToday = $previewResponse.paymentPreview.dueOnSigningAmount.amount

$response = [ordered]@{
  transactionSummary = [ordered]@{
    refund = $dueOnSigningAmount - $transactionCost
    fee    = $dueOnSigningAmount
    credit = [ordered]@{
      before  = [Math]::Max(0.0, [decimal]$previewResponse.accountBalanceBeforeUpdate.amount)
      applied = [Math]::Max(0.0, $transactionCost - $dueToday)
      after   = [Math]::Max(0.0, [decimal]$previewResponse.accountBalanceAfterUpdate.amount)
    }
  }
  dueToday           = $dueToday
}

Write-Host "TGG API Response:"
Write-Host (ConvertTo-Json $response -Depth 10)
Write-Host ""


Write-Host "Due today: $($dueToday.ToString("C"))"

$paymentRequestToken = $null

if ($dueToday -gt 0) {
  Write-Host "  - Creating payment token..."
  $paymentRequestBody = ConvertTo-Json @{
    amount                  = $dueToday
    scope                   = 'ECOM'
    customerId              = $memberId
    permittedPaymentChoices = @("CREDIT_CARD")
    referenceText           = "Membership Switch"
  }
  $sessionToken = Invoke-RestMethod -Uri "$baseUrl/v1/payments/user-session" -Method Post -Headers @{ 'x-api-key' = $apiKey } -Body $paymentRequestBody -ContentType 'application/json'

  Write-Host "  - Session Token: $($sessionToken.token)" -ForegroundColor Green
  Write-Host "    http://localhost:3000/payment-page.html?paymentSessionToken=$($sessionToken.token)" -ForegroundColor DarkGray

  $paymentRequestToken = Read-Host -Prompt "    Enter payment request token"
}

Write-Host "Performing switch..."

$switchBody = @{
  configId                   = $($switchOption.id)
  membershipOfferTermId      = $destination.termId
  sourceContractId           = $primaryContract.id
  startDate                  = (Get-Date).ToString('yyyy-MM-dd')
  selectedOptionalModuleIds  = $previewBody.selectedOptionalModuleIds
  initialPaymentRequestToken = $paymentRequestToken
  offsetReleasedPayments     = $true
}

$switchResponse = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$memberId/membership-switch" -Method Post -Headers @{ 'x-api-key' = $apiKey } -Body (ConvertTo-Json $switchBody) -ContentType 'application/json'

Write-Host "Done!"