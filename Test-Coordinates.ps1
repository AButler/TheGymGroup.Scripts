$ErrorActionPreference = 'Stop'

$tenant = 'prod'
$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]

$csvGyms = Import-Csv -Path "D:\temp\tgg\BranchCoordinates 2.csv"

$outputFile = "D:\temp\tgg\gym-coordinates.csv"

"StudioId,StudioName,Latitude,Longitude" | Out-File -FilePath $outputFile -Encoding utf8

foreach ($gymId in $gymIds.Keys) {
  if ($gymId -eq 'CrossStudio') {
    continue
  }

  $gymName = $gymIds[$gymId].name

  Write-Host "[$gymId] $gymName"

  $csvGym = $csvGyms | Where-Object { $_.BranchName -eq "The Gym - $gymName" } | Select-Object -First 1

  if ($null -eq $csvGym) {
    $csvGym = $csvGyms | Where-Object { $_.BranchName -eq "The Gym - $($gymName -replace 'London ', '')" } | Select-Object -First 1
  }

  if ($null -eq $csvGym) {
    Write-Host "  * No gym in CSV" -ForegroundColor Yellow
    "$gymId,`"$gymName`",," | Out-File -FilePath $outputFile -Encoding utf8 -Append
    continue
  }

  "$gymId,`"$gymName`",$($csvGym.Latitude),$($csvGym.Longitude)" | Out-File -FilePath $outputFile -Encoding utf8 -Append
}

Write-Host "Done!"