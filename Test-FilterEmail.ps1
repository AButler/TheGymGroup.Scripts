$ErrorActionPreference = 'Stop'

$inputFilename = "D:\temp\tgg\2026-08-21-stripe-enhanced-with-pgn-mandate.csv"
$outputFilename = "D:\temp\tgg\2026-08-21-stripe-enhanced-with-pgn-filtered.csv"

$rows = Import-Csv -Path $inputFilename

"stripe_customer_id,stripe_payment_method_id,email,name,payment_method_type,sortCode,accountNumber,mandate_status,mandate_ref,found_in_pgn" | Out-File -FilePath $outputFilename -Encoding utf8

foreach ($row in $rows) {
  if ($row.email -eq "paulinna211@gmail.com") {
    continue
  }

  if ($row.email -like "*@thinktribe.com") {
    continue
  }

  if ($row.email -like "*@thegymgroup.com") {
    continue
  }

  if ($row.email -like "*@tgg.com") {
    continue
  }

  if ($row.email -like "*@example.com") {
    continue
  }

  if ($row.email -like "*@test.com") {
    continue
  }

  "$($row.stripe_customer_id),$($row.stripe_payment_method_id),`"$($row.email)`",`"$($row.name)`",$($row.payment_method_type),$($row.sortCode),$($row.accountNumber),$($row.mandate_status),$($row.mandate_ref),$($row.found_in_pgn)" | Out-File -FilePath $outputFilename -Encoding utf8 -Append
}