$ErrorActionPreference = 'Stop'

$useConfirmationToken = $true
$stripeApiKey = $env:DEV_STRIPE_API_KEY
$pgnApiKey = '04dd38d9-5678-44a3-a35e-e01865f85689'
$pgnBaseUrl = 'https://tgg-dev.open-api.sandbox.perfectgym.com'
$pgnPaymentBaseUrl = 'https://upc.sandbox.payment.sportalliance.com'
$pgnWebBaseUrl = $pgnBaseUrl -replace '.open-api.', '.web.'

if ([string]::IsNullOrEmpty($stripeApiKey)) {
  throw "STRIPE_API_KEY environment variable is not set."
}

function Wait-ForPaymentStatus ([string]$PaymentSessionToken, [string]$PaymentRequestToken, [string[]]$Statuses) {
  while ($true) {
    $paymentStatusResponse = Invoke-RestMethod -Uri "$pgnPaymentBaseUrl/api/v1/payments/$PaymentRequestToken" -Method Get -Headers @{ 'X-User-Payment-Session-Token' = $PaymentSessionToken }
    if ($Statuses -contains $paymentStatusResponse.status) {
      #Write-Host (ConvertTo-Json $paymentStatusResponse -Depth 10) -ForegroundColor DarkGray
      Write-Host "  - Current status: $($paymentStatusResponse.status)" -ForegroundColor Green
      return $paymentStatusResponse
    }
    Write-Host "  - Current status: $($paymentStatusResponse.status)" -ForegroundColor Yellow
    Start-Sleep -Seconds 1
  }
}

$stripeHeaders = @{ 
  'Authorization'  = "Bearer $stripeApiKey" 
  'Stripe-Version' = '2026-08-12.preview'
}

$paymentRequestBody = @{
  amount                  = 0
  scope                   = 'MEMBER_ACCOUNT'
  permittedPaymentChoices = @("BACS")
  referenceText           = 'BACS test'
}

Write-Host "Creating PerfectGym payment session token..."
$sessionToken = Invoke-RestMethod -Uri "$pgnBaseUrl/v1/payments/user-session" -Method Post -Headers @{ 'x-api-key' = $pgnApiKey } -Body (ConvertTo-Json $paymentRequestBody) -ContentType 'application/json'

Write-Host "Starting PerfectGym payment request process..."
$paymentToken = Invoke-RestMethod -Uri "$pgnPaymentBaseUrl/api/v1/payment-requests" -Method Post -Headers @{ 'X-User-Payment-Session-Token' = $sessionToken.token }

$paymentTokenResponse = Invoke-RestMethod -Uri "$pgnPaymentBaseUrl/api/v1/payments/$($paymentToken.token)" -Method Post -Headers @{ 'X-User-Payment-Session-Token' = $sessionToken.token; 'Content-Type' = 'application/json' } -Body (ConvertTo-Json @{ paymentMethod = 'BACS' })

Write-Host "Waiting for PerfectGym payment request to be CREATED or AUTHENTICATED..."
$paymentTokenResponse = Wait-ForPaymentStatus -PaymentSessionToken $sessionToken.token -PaymentRequestToken $paymentToken.token -Statuses @('CREATED', 'AUTHENTICATED')

$setupIntentSecret = $paymentTokenResponse.paymentProviderDetails.clientSecret

$metadata = @()

foreach ($key in $paymentTokenResponse.paymentProviderDetails.metadata.PSObject.Properties) {
  $metadata += @{ Key = $key.Name; Value = $key.Value }
}

$setupIntentId = $setupIntentSecret -split '_secret_' | Select-Object -First 1

if ($useConfirmationToken) {
  Write-Host "Creating confirmation token for setup intent..."
  $createConfirmationTokenBody = @{
    'payment_method_data[type]'                                  = 'bacs_debit'
    'payment_method_data[billing_details][name]'                 = "Andrew Butler"
    'payment_method_data[billing_details][email]'                = "andrew.butler+stripeddpaymentmethod@thegymgroup.com"
    'payment_method_data[billing_details][address][line1]'       = "123 Main St"
    'payment_method_data[billing_details][address][line2]'       = "Apt 4B"
    'payment_method_data[billing_details][address][city]'        = "London"
    'payment_method_data[billing_details][address][postal_code]' = "E1 6AN"
    'payment_method_data[billing_details][address][country]'     = "GB"
    'payment_method_data[bacs_debit][sort_code]'                 = "108800"
    'payment_method_data[bacs_debit][account_number]'            = "00012345"
    setup_future_usage                                           = "off_session"
  }

  foreach ($meta in $metadata) {
    $createConfirmationTokenBody["payment_method_data[metadata][$($meta.Key)]"] = $meta.Value
  }

  $confirmationToken = Invoke-RestMethod -Uri "https://api.stripe.com/v1/test_helpers/confirmation_tokens" -Method Post -Headers $stripeHeaders -Body $createConfirmationTokenBody -ContentType "application/x-www-form-urlencoded"
}
else {
  $updateSetupIntentBody = @{
    'payment_method_data[type]'                                  = 'bacs_debit'
    'payment_method_data[billing_details][name]'                 = "Andrew Butler"
    'payment_method_data[billing_details][email]'                = "andrew.butler+stripeddpaymentmethod@thegymgroup.com"
    'payment_method_data[billing_details][address][line1]'       = "123 Main St"
    'payment_method_data[billing_details][address][line2]'       = "Apt 4B"
    'payment_method_data[billing_details][address][city]'        = "London"
    'payment_method_data[billing_details][address][postal_code]' = "E1 6AN"
    'payment_method_data[billing_details][address][country]'     = "GB"
    'payment_method_data[bacs_debit][sort_code]'                 = "108800"
    'payment_method_data[bacs_debit][account_number]'            = "00012345"
  }

  foreach ($meta in $metadata) {
    $updateSetupIntentBody["payment_method_data[metadata][$($meta.Key)]"] = $meta.Value
  }

  Write-Host "Updating Stripe setup intent with BACS details..."
  $updateSetupIntent = Invoke-RestMethod -Uri "https://api.stripe.com/v1/setup_intents/$setupIntentId" -Method POST -Headers $stripeHeaders -Body $updateSetupIntentBody -ContentType "application/x-www-form-urlencoded"
}

$confirmSetupIntentBody = @{
}

if ($useConfirmationToken) {
  $confirmSetupIntentBody['confirmation_token'] = $confirmationToken.id
}
else {
  $confirmSetupIntentBody['mandate_data[customer_acceptance][type]'] = "offline"
  $confirmSetupIntentBody['return_url'] = "https://thegymgroup.com"
}

Write-Host "Confirming Stripe setup intent..."
$confirmResponse = Invoke-RestMethod -Uri "https://api.stripe.com/v1/setup_intents/$setupIntentId/confirm" -Method POST -Headers $stripeHeaders -Body $confirmSetupIntentBody -ContentType "application/x-www-form-urlencoded"

Write-Host "Authenticating PerfectGym payment request..."
$paymentTokenResponse = Invoke-RestMethod -Uri "$pgnPaymentBaseUrl/api/v1/payments/$($paymentToken.token)/authenticate" -Method Put -Headers @{ 'X-User-Payment-Session-Token' = $sessionToken.token; 'Content-Type' = 'application/json' } -Body (ConvertTo-Json @{  })

Write-Host "Waiting for PerfectGym payment request to be PREAUTHED..."
$paymentTokenResponse = Wait-ForPaymentStatus -PaymentSessionToken $sessionToken.token -PaymentRequestToken $paymentToken.token -Statuses @('PREAUTHED')

# New recurring payment request token is ready to use
$recurringPaymentRequestToken = $paymentToken.token

Write-Host "Payment request token generated"

Write-Host "Creating customer..."
$randomNumber = Get-Random -Maximum 1000000
$createMemberRequestBody = ConvertTo-Json @{
  firstName           = 'DD Test'
  lastName            = "User $randomNumber"
  email               = "andrew.butler+$randomNumber@thegymgroup.com"
  phone               = '01234567890'
  dateOfBirth         = '2000-01-01'
  street              = '1 Test Street'
  city                = 'Test City'
  zipCode             = 'TE5 7ST'
  countryCode         = 'GB'
  language            = @{ languageCode = 'en'; countryCode = 'GB' }
  paymentRequestToken = $recurringPaymentRequestToken
}

$createMemberResponse = Invoke-RestMethod -Uri "$pgnBaseUrl/v1/customers/create" -Method Post -Headers @{ 'x-api-key' = $pgnApiKey } -Body $createMemberRequestBody -ContentType 'application/json'

Write-Host "Customer created successfully"
$memberId = $createMemberResponse.customerId

Write-Host "  - Customer ID: $memberId"
Write-Host "  - $pgnWebBaseUrl/#/customermanagement/$memberId/overview" -ForegroundColor DarkGray

# $customerId = "cus_VBaECgnjmnygv4"

# $paymentMethodBody = @{
#   type                                    = "bacs_debit"
#   'billing_details[name]'                 = "Andrew Butler"
#   'billing_details[email]'                = "andrew.butler+stripeddpaymentmethod@thegymgroup.com"
#   'billing_details[address][line1]'       = "123 Main St"
#   'billing_details[address][line2]'       = "Apt 4B"
#   'billing_details[address][city]'        = "London"
#   'billing_details[address][postal_code]' = "E1 6AN"
#   'billing_details[address][country]'     = "GB"
#   'bacs_debit[sort_code]'                 = "108800"
#   'bacs_debit[account_number]'            = "00012345"
# }

# $paymentMethod = Invoke-RestMethod -Uri "https://api.stripe.com/v1/payment_methods" -Method POST -Headers $stripeHeaders -Body $paymentMethodBody -ContentType "application/x-www-form-urlencoded"
# $paymentMethodId = $paymentMethod.id

# Write-Output "Payment Method ID: $paymentMethodId"

# $attachBody = @{
#   customer = $customerId
# }
# $attachResponse = Invoke-RestMethod -Uri "https://api.stripe.com/v1/payment_methods/$paymentMethodId/attach" -Method POST -Headers $stripeHeaders -Body $attachBody -ContentType "application/x-www-form-urlencoded"

# $setupIntentBody = @{
#   customer                             = $customerId
#   payment_method                       = $paymentMethodId
#   'automatic_payment_methods[enabled]' = $true
# }

# $setupIntent = Invoke-RestMethod -Uri "https://api.stripe.com/v1/setup_intents" -Method POST -Headers $stripeHeaders -Body $setupIntentBody -ContentType "application/x-www-form-urlencoded"
# $setupIntentId = $setupIntent.id

# Write-Output "Setup Intent ID: $setupIntentId"

# $confirmSetupIntentBody = @{
#   payment_method                            = $paymentMethodId
#   return_url                                = "https://thegymgroup.com"
#   'mandate_data[customer_acceptance][type]' = "offline"
# }

# Invoke-RestMethod -Uri "https://api.stripe.com/v1/setup_intents/$setupIntentId/confirm" -Method POST -Headers $stripeHeaders -Body $confirmSetupIntentBody -ContentType "application/x-www-form-urlencoded"