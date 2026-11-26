$ErrorActionPreference = 'Stop'

$inputFile = "C:\Users\anbutler\Downloads\members-no-gender.csv"
$outputFile = "D:\temp\tgg\members-no-gender-out.csv"

$today = [DateTime]::UtcNow
#$start = [DateTime]::Parse("2026-08-11T00:00:00Z")
#$end = [DateTime]::Parse("2026-08-12T23:59:59Z")

$rows = Import-Csv -Path $inputFile

$baseUrl = "https://thegymgroup.open-api.perfectgym.com"
$tenant = 'prod'
$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]
$crossStudioApiKey = $gymIds['CrossStudio'].apiKey

"MemberId,FirstName,LastName,DateOfBirth,Disability,Pin,Gender,AccessRestriction,Frozen,StudioId,StudioName,MembershipId,MembershipStartDate,MembershipEndDate,MembershipProductName,MembershipProductTier,MembershipProductVariant,MembershipProductVariantLength,AdditionalGym1,AdditionalGym2,AdditionalGym3,AdditionalGym4" | Out-File -FilePath $outputFile -Encoding utf8

foreach ($row in $rows) {
  #$memberNumber = $row."Membership No."
  $memberId = $row.customer_id

  Write-Host "Member: $memberId"

  #$member = Invoke-RestMethod -Uri "$baseUrl/v1/cross-studio/customers/by?customerNumber=$memberNumber" -Method Get -Headers @{ 'x-api-key' = $crossStudioApiKey }
  $member = Invoke-RestMethod -Uri "$baseUrl/v1/cross-studio/customers/$memberId" -Method Get -Headers @{ 'x-api-key' = $crossStudioApiKey }

  #$memberId = $member.id
  $studioId = $member.studioId
  $studioName = $gymIds[$studioId.ToString()].name
  $pin = $member.accessMediums | Where-Object { $_.type -eq 'PIN' } | Select-Object -ExpandProperty value -First 1
  $accessRestriction = $member.accessRestrictions | Select-Object -ExpandProperty reason -First 1
  $disabilityValue = $member.additionalInformationFieldAssignments | Where-Object { $_.name -eq 'Has Disability' } | Select-Object -ExpandProperty value -First 1
  $disability = $disabilityValue -eq 'true'
  $dob = [string]::IsNullOrEmpty($member.dateOfBirth) ? $null : [DateTime]::Parse($member.dateOfBirth).ToString("yyyy-MM-dd")

  $apiKey = $gymIds[$studioId.ToString()].apiKey

  if ($null -eq $apiKey) {
    Write-Host "  * No API key: $studioId" -ForegroundColor Yellow
    continue
  }

  $contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts?status=ACTIVE" -Method Get -Headers @{ 'x-api-key' = $apiKey }

  $anyContracts = $false
  $dates = @()

  $memberAdditionalGyms = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/checkin-studios" -Method Get -Headers @{ 'x-api-key' = $apiKey }

  foreach ($contract in $contracts) {
    $contractStartDate = [DateTime]::Parse($contract.startDate, [CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal)
    #if ($contractStartDate -lt $start -or $contractStartDate -ge $end) {
    #$dates += $contractStartDate.ToString("yyyy-MM-dd")
    #continue
    #}

    $idlePeriodResponse = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$($contract.id)/self-service/idle-periods" -Method Get -Headers @{ 'x-api-key' = $apiKey }
    $idlePeriod = $idlePeriodResponse.currentAndUpcomingIdlePeriods | Where-Object { $_.startDate -lt $today -and ($_.endDate -gt $today -or $_.unlimited) } | Select-Object -First 1

    $frozen = $null -ne $idlePeriod

    $anyContracts = $true

    $contractEndDate = [DateTime]::Parse($contract.endDate, [CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal)

    Write-Host "  * $($contract.id): $($contract.startDate) - $($contract.endDate) ($($contract.rateName))"
    
    $tierRateCode = $contract.rateCodes | Where-Object { $_.name -like 'Tier: *' } | Select-Object -ExpandProperty name -First 1
    $variantRateCode = $contract.rateCodes | Where-Object { $_.name -like 'Variant: *' } | Select-Object -ExpandProperty name -First 1

    $tier = $tierRateCode -replace 'Tier: ', ''
    $variant = $variantRateCode -replace 'Variant: ', ''

    $variantLength = $variant -eq 'Fixed' ? "$($contract.term.periodValue) $($contract.term.periodUnit)" : ''
    $startDate = $contractStartDate.ToString("yyyy-MM-dd")
    $endDate = $variant -eq 'Fixed' ? $contractEndDate.ToString("yyyy-MM-dd") : ''

    $additionalGyms = $memberAdditionalGyms | Where-Object { $_.contractId -eq $contract.id } | Select-Object -ExpandProperty checkinStudioIds

    if ($null -eq $additionalGyms) {
      $additionalGyms = @()
    }

    if ($additionalGyms.Count -gt 4) {
      Write-Host "  * More than 4 additional gyms" -ForegroundColor Yellow
    }

    "$memberId,`"$($member.firstName)`",`"$($member.lastName)`",$dob,$disability,$pin,$($member.gender),`"$accessRestriction`",$frozen,$studioId,`"$studioName`",mem-$($contract.id),$startDate,$endDate,$($contract.rateName),$tier,$variant,$variantLength,$($additionalGyms[0]),$($additionalGyms[1]),$($additionalGyms[2]),$($additionalGyms[3])" | Out-File -FilePath $outputFile -Encoding utf8 -Append
  }

  if (!$anyContracts) {
    Write-Host "  * No contracts" -ForegroundColor Red
    foreach ($date in $dates) {
      Write-Host "    - $date" -ForegroundColor Yellow
    }
  }
}