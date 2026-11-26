$ErrorActionPreference = "Stop"

$sourceFile = "D:\temp\tgg\tgg-eun-prod-backend-membership-worker-sbque-scheduled-20260804.csv"
$outputFile = [IO.Path]::ChangeExtension($sourceFile, ".out.csv")

Write-Host "Input File  : $sourceFile"
Write-Host "Output File : $outputFile"

$baseUrl = "https://thegymgroup.open-api.perfectgym.com"
$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)['prod']

function Check-ActivateMembership(
  [string]$BodyString
) {

  $body = ConvertFrom-Json $BodyString

  $memberId = $body.member.memberId
  $membershipId = $body.membership.membershipId
  $gymId = $body.membership.gymId
  $startDate = $body.membership.startDate

  $apiKey = $gymIds[$gymId].apiKey

  if ([string]::IsNullOrEmpty($apiKey)) {
    return @{ Status = "Unknown-Studio"; Data = @{ MemberId = $memberId; MembershipId = $membershipId; GymId = $gymId } }
  }

  if ($membershipId -like 'mem-*') {
    $contractId = $membershipId.Substring(4)
    $type = "Contract"
  }
  elseif ($membershipId -like 'pass-*') {
    $contractId = $membershipId.Substring(5)
    $type = "Pass"
  }
  else {
    return @{ Status = "Unknown-MembershipId"; Data = @{ MemberId = $memberId; MembershipId = $membershipId } }
  }

  if ($type -eq "Contract") {
    $contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Headers @{ "x-api-key" = $apiKey }
    $contract = $contracts | Where-Object { $_.id -eq $contractId }

    if ($null -eq $contract) {
      return @{ Status = "ContractNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId } }
    }

    $contractStartDate = $contract.startDate

    if ($contractStartDate -eq $startDate.ToString("yyyy-MM-dd")) {
      return @{ Status = "OK" }
    }
    else {
      return @{ Status = "IncorrectStartDate"; Data = @{ ContractStartDate = $contractStartDate; ScheduledStartDate = $startDate } }
    }
  }
  elseif ($type -eq "Pass") {
    $passes = Invoke-RestMethod -Uri "$baseUrl/v1/online-offers/$memberId/purchased" -Headers @{ "x-api-key" = $apiKey }
    $pass = $passes | Where-Object { $_.onlineOfferPurchaseId -eq $contractId }

    if ($null -eq $pass) {
      return @{ Status = "PassNotFound"; Data = @{ MemberId = $memberId; OnlineOfferPurchaseId = $contractId; MembershipId = $membershipId } }
    }

    $passStartDate = $pass.validFrom

    if ($passStartDate -eq $startDate.ToString("yyyy-MM-dd")) {
      return @{ Status = "OK" }
    }
    else {
      return @{ Status = "IncorrectStartDate"; Data = @{ PassStartDate = $passStartDate; ScheduledStartDate = $startDate } }
    }
  }

  return @{ Status = "Unknown" }
}

function Check-ExpireMembership(
  [string]$BodyString
) {

  $body = ConvertFrom-Json $BodyString

  $memberId = $body.member.memberId
  $membershipId = $body.membership.membershipId
  $gymId = $body.membership.gymId
  $endDate = $body.membership.endDate

  $apiKey = $gymIds[$gymId].apiKey

  if ([string]::IsNullOrEmpty($apiKey)) {
    return @{ Status = "Unknown-Studio"; Data = @{ MemberId = $memberId; MembershipId = $membershipId; GymId = $gymId } }
  }

  if ($membershipId -like 'mem-*') {
    $contractId = $membershipId.Substring(4)
    $type = "Contract"
  }
  elseif ($membershipId -like 'pass-*') {
    $contractId = $membershipId.Substring(5)
    $type = "Pass"
  }
  else {
    return @{ Status = "Unknown-MembershipId"; Data = @{ MemberId = $memberId; MembershipId = $membershipId } }
  }

  if ($type -eq "Contract") {
    $contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Headers @{ "x-api-key" = $apiKey }
    $contract = $contracts | Where-Object { $_.id -eq $contractId }

    if ($null -eq $contract) {
      return @{ Status = "ContractNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId } }
    }

    $variantRateCode = $contract.rateCodes | Where-Object { $_.name -like "Variant: *" } | Select-Object -First 1
    if (!$variantRateCode) {
      return @{ Status = "NoVariantRateCode"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; RateCodes = $contract.rateCodes } }
    }

    if ($variantRateCode.name -ne "Variant: Fixed") {
      return @{ Status = "NotExpiringMembership"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; RateCode = $variantRateCode } }
    }

    $contractEndDate = $contract.endDate

    if ($contractEndDate -eq $endDate.ToString("yyyy-MM-dd")) {
      return @{ Status = "OK" }
    }
    else {
      return @{ Status = "IncorrectEndDate"; Data = @{ ContractEndDate = $contractEndDate; ScheduledEndDate = $endDate } }
    }
  }
  elseif ($type -eq "Pass") {
    $passes = Invoke-RestMethod -Uri "$baseUrl/v1/online-offers/$memberId/purchased" -Headers @{ "x-api-key" = $apiKey }
    $pass = $passes | Where-Object { $_.onlineOfferPurchaseId -eq $contractId }

    if ($null -eq $pass) {
      return @{ Status = "PassNotFound"; Data = @{ MemberId = $memberId; OnlineOfferPurchaseId = $contractId; MembershipId = $membershipId } }
    }

    $passEndDate = $pass.expiryDate

    if ($passEndDate -eq $endDate.ToString("yyyy-MM-dd")) {
      return @{ Status = "OK" }
    }
    else {
      return @{ Status = "IncorrectEndDate"; Data = @{ PassEndDate = $passEndDate; ScheduledEndDate = $endDate } }
    }
  }

  return @{ Status = "Unknown" }
}

function Check-CancelMembership(
  [string]$BodyString
) {

  $body = ConvertFrom-Json $BodyString

  $memberId = $body.member.memberId
  $membershipId = $body.membership.membershipId
  $gymId = $body.membership.gymId
  $cancellationDate = $body.membership.cancellationDate

  $apiKey = $gymIds[$gymId].apiKey

  if ([string]::IsNullOrEmpty($apiKey)) {
    return @{ Status = "Unknown-Studio"; Data = @{ MemberId = $memberId; MembershipId = $membershipId; GymId = $gymId } }
  }

  if ($membershipId -like 'mem-*') {
    $contractId = $membershipId.Substring(4)
  }
  else {
    return @{ Status = "Unknown-MembershipId"; Data = @{ MemberId = $memberId; MembershipId = $membershipId } }
  }
  
  $contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Headers @{ "x-api-key" = $apiKey }
  $contract = $contracts | Where-Object { $_.id -eq $contractId }

  if ($null -eq $contract) {
    return @{ Status = "ContractNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId } }
  }

  $contractCancellationDate = $contract.cancellationDate

  if ($contractCancellationDate -eq $cancellationDate.ToString("yyyy-MM-dd")) {
    return @{ Status = "OK" }
  }
  else {
    return @{ Status = "IncorrectCancellationDate"; Data = @{ ContractCancellationDate = $contractCancellationDate; ScheduledCancellationDate = $cancellationDate } }
  }

  return @{ Status = "Unknown" }
}

function Check-CancelMembershipAddon(
  [string]$BodyString
) {

  $body = ConvertFrom-Json $BodyString

  $memberId = $body.member.memberId
  $membershipId = $body.membership.membershipId
  $addonId = $body.membership.addonId
  $gymId = $body.membership.gymId
  $cancellationDate = $body.membership.cancellationDate

  $apiKey = $gymIds[$gymId].apiKey

  if ([string]::IsNullOrEmpty($apiKey)) {
    return @{ Status = "Unknown-Studio"; Data = @{ MemberId = $memberId; MembershipId = $membershipId; AddOnId = $addonId; GymId = $gymId } }
  }

  if ($membershipId -like 'mem-*') {
    $contractId = $membershipId.Substring(4)
  }
  else {
    return @{ Status = "Unknown-MembershipId"; Data = @{ MemberId = $memberId; MembershipId = $membershipId; AddOnId = $addonId } }
  }
  
  $contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Headers @{ "x-api-key" = $apiKey }
  $contract = $contracts | Where-Object { $_.id -eq $contractId }

  if ($null -eq $contract) {
    $contractWithAddon = $contracts | Where-Object { $_.moduleContracts.id -eq $contractId }

    if ($null -ne $contractWithAddon) {
      $matchingAddOn = $contractWithAddon.moduleContracts | Where-Object { $_.id -eq $contractId }
      $addonCancellationDate = $matchingAddOn.cancellationDate

      if ($addonCancellationDate -eq $cancellationDate.ToString("yyyy-MM-dd")) {
        if ($addonId -ne "1210395494") {
          return @{ Status = "NoopAddon"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; AddOnId = $addonId } }
        }
        return @{ Status = "MembershipIsAddOn"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; AddOnId = $addonId } }
      }
      else {
        if ($addonId -ne "1210395494") {
          return @{ Status = "NoopAddon"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; AddOnId = $addonId } }
        }
        return @{ Status = "MembershipIsAddonAndDateWrong"; Data = @{ AddOnCancellationDate = $addonCancellationDate; ScheduledCancellationDate = $cancellationDate } }
      }
    }
  }

  if ($null -eq $contract) {
    return @{ Status = "ContractNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; AddOnId = $addonId } }
  }

  $addon = $contract.moduleContracts | Where-Object { $_.id -eq $addonId }

  if ($null -eq $addon) {
    return @{ Status = "AddOnNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; AddOnId = $addonId } }
  }

  $addonCancellationDate = $addon.cancellationDate

  if ($addonCancellationDate -eq $cancellationDate.ToString("yyyy-MM-dd")) {
    return @{ Status = "OK" }
  }
  else {
    return @{ Status = "IncorrectCancellationDate"; Data = @{ AddOnCancellationDate = $addonCancellationDate; ScheduledCancellationDate = $cancellationDate } }
  }

  return @{ Status = "Unknown" }
}

function Check-ActivateMembershipFreeze(
  [string]$BodyString
) {
  if ($BodyString -like '{"commandType":*') {
    return @{ Status = "Ignoring-PerfectGym"; Data = @{ BodyString = $BodyString } }
  }

  $body = ConvertFrom-Json $BodyString

  $memberId = $body.member.memberId
  $membershipId = $body.membership.membershipId
  $gymId = $body.membership.gymId
  $freezePeriodId = $body.membership.freezePeriod.freezePeriodId
  $freezeStart = $body.membership.freezePeriod.startDate

  $apiKey = $gymIds[$gymId].apiKey

  if ([string]::IsNullOrEmpty($apiKey)) {
    return @{ Status = "Unknown-Studio"; Data = @{ MemberId = $memberId; MembershipId = $membershipId; GymId = $gymId } }
  }

  if ($membershipId -like 'mem-*') {
    $contractId = $membershipId.Substring(4)
  }
  else {
    return @{ Status = "Unknown-MembershipId"; Data = @{ MemberId = $memberId; MembershipId = $membershipId } }
  }
  
  $contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Headers @{ "x-api-key" = $apiKey }
  $contract = $contracts | Where-Object { $_.id -eq $contractId }

  if ($null -eq $contract) {
    return @{ Status = "ContractNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId } }
  }

  $idlePeriods = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$contractId/self-service/idle-periods" -Headers @{ "x-api-key" = $apiKey }
  $idlePeriod = $idlePeriods.currentAndUpcomingIdlePeriods | Where-Object { $_.id -eq $freezePeriodId }

  if ($null -eq $idlePeriod) {
    return @{ Status = "IdlePeriodNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; FreezePeriodId = $freezePeriodId } }
  }

  $idlePeriodStart = $idlePeriod.startDate

  if ($idlePeriodStart -eq $freezeStart.ToString("yyyy-MM-dd")) {
    return @{ Status = "OK" }
  }
  else {
    return @{ Status = "IncorrectFreezeStart"; Data = @{ FreezePeriodStart = $freezeStart; IdlePeriodStart = $idlePeriodStart } }
  }

  return @{ Status = "Unknown" }
}

function Check-ExpireMembershipFreeze(
  [string]$BodyString
) {
  if ($BodyString -like '{"commandType":*') {
    return @{ Status = "Ignoring-PerfectGym"; Data = @{ BodyString = $BodyString } }
  }

  $body = ConvertFrom-Json $BodyString

  $memberId = $body.member.memberId
  $membershipId = $body.membership.membershipId
  $gymId = $body.membership.gymId
  $freezePeriodId = $body.membership.freezePeriod.freezePeriodId
  $freezeEnd = $body.membership.freezePeriod.endDate

  $apiKey = $gymIds[$gymId].apiKey

  if ([string]::IsNullOrEmpty($apiKey)) {
    return @{ Status = "Unknown-Studio"; Data = @{ MemberId = $memberId; MembershipId = $membershipId; GymId = $gymId } }
  }

  if ($membershipId -like 'mem-*') {
    $contractId = $membershipId.Substring(4)
  }
  else {
    return @{ Status = "Unknown-MembershipId"; Data = @{ MemberId = $memberId; MembershipId = $membershipId } }
  }
  
  $contracts = Invoke-RestMethod -Uri "$baseUrl/v1/customers/$memberId/contracts" -Headers @{ "x-api-key" = $apiKey }
  $contract = $contracts | Where-Object { $_.id -eq $contractId }

  if ($null -eq $contract) {
    return @{ Status = "ContractNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId } }
  }

  $idlePeriods = Invoke-RestMethod -Uri "$baseUrl/v1/memberships/$contractId/self-service/idle-periods" -Headers @{ "x-api-key" = $apiKey }
  $idlePeriod = $idlePeriods.currentAndUpcomingIdlePeriods | Where-Object { $_.id -eq $freezePeriodId }

  if ($null -eq $idlePeriod) {
    return @{ Status = "IdlePeriodNotFound"; Data = @{ MemberId = $memberId; ContractId = $contractId; MembershipId = $membershipId; FreezePeriodId = $freezePeriodId } }
  }

  $idlePeriodEnd = $idlePeriod.endDate

  if ($idlePeriodEnd -eq $freezeEnd.ToString("yyyy-MM-dd")) {
    return @{ Status = "OK" }
  }
  else {
    return @{ Status = "IncorrectFreezeEnd"; Data = @{ FreezePeriodEnd = $freezeEnd; IdlePeriodEnd = $idlePeriodEnd } }
  }

  return @{ Status = "Unknown" }
}

$rows = Import-Csv -Path $sourceFile

"MessageId,CommandType,ScheduledAt,Sequence,Body,Resolution,Data" | Out-File -FilePath $outputFile -Encoding UTF8

foreach ($row in $rows) {
  $messageId = $row."Msg Id"
  $scheduledAt = $row."Scheduled At"
  $sequence = $row."Sequence #"
  $body = $row.Body

  $escapedBody = $body.Replace('"', '""')

  $properties = ConvertFrom-Json ($row."All Properties")
  $commandType = $properties.commandType

  switch ($commandType) {
    "ActivateMembership" {
      $result = Check-ActivateMembership -BodyString $body
    }
    "ExpireMembership" {
      $result = Check-ExpireMembership -BodyString $body
    }
    "CancelMembership" {
      $result = Check-CancelMembership -BodyString $body
    }
    "CancelMembershipAddOn" {
      $result = Check-CancelMembershipAddOn -BodyString $body
    }
    "ActivateMembershipFreeze" {
      $result = Check-ActivateMembershipFreeze -BodyString $body
    }
    "ExpireMembershipFreeze" {
      $result = Check-ExpireMembershipFreeze -BodyString $body
    }
    $null {
      $result = @{ Status = "Ignoring-PerfectGym"; Data = @{ CommandType = $commandType; MessageType = $properties.messageType } }
    }
    default {
      $result = @{ Status = "NotChecked"; Data = @{ CommandType = $commandType } }
    }
    
  }

  $data = if ($result.Data) { (ConvertTo-Json $result.Data -Compress).Replace('"', '""') } else { "" }

  "$messageId,$commandType,$scheduledAt,$sequence,`"$escapedBody`",$($result.Status),`"$data`"" | Out-File -FilePath $outputFile -Append -Encoding UTF8
}

Write-Host "Done!"