$ErrorActionPreference = "Stop"

$cSharpCode = @"
using System;

public static class DistanceCalculator
{
    private const double EarthRadiusKilometers = 6371.0;

    public static double CalculateDistance(double lat1, double lon1, double lat2, double lon2)
    {
        double dLat = ToRadians(lat2 - lat1);
        double dLon = ToRadians(lon2 - lon1);

        double rLat1 = ToRadians(lat1);
        double rLat2 = ToRadians(lat2);

        double a = Math.Sin(dLat / 2) * Math.Sin(dLat / 2) +
                   Math.Sin(dLon / 2) * Math.Sin(dLon / 2) * Math.Cos(rLat1) * Math.Cos(rLat2);
                   
        double c = 2 * Math.Atan2(Math.Sqrt(a), Math.Sqrt(1 - a));

        return EarthRadiusKilometers * c;
    }

    private static double ToRadians(double angle)
    {
        return angle * (Math.PI / 180.0);
    }
}
"@

# Load the C# code into the PowerShell session
Add-Type -TypeDefinition $cSharpCode

$baseUrl = "https://thegymgroup.open-api.perfectgym.com"
$tenant = 'prod'
$gymIds = (ConvertFrom-Json (Get-Content (Join-Path $PSScriptRoot 'api-keys.json') -Raw) -AsHashtable)[$tenant]

$csvGyms = Import-Csv -Path "D:\temp\tgg\gym-coordinates.csv"

$outputFile = "D:\temp\tgg\gym-coordinates-comparison.csv"

"GymId,GymName,PGN_Latitude,PGN_Longitude,CSV_Latitude,CSV_Longitude,Distance_miles" | Out-File -FilePath $outputFile -Encoding utf8

foreach ($csvGym in $csvGyms) {
  $gymId = $csvGym.StudioId
  $gymName = $csvGym.StudioName

  Write-Host "[$gymId] $gymName"

  $apiKey = $gymIds[$gymId].apiKey

  $gym = Invoke-RestMethod -Uri "$baseUrl/v1/studios/information" -Method Get -Headers @{ 'x-api-key' = $apiKey }

  $lat = $gym.location.latitude
  $lng = $gym.location.longitude

  $csvlat = $csvGym.Latitude
  $csvlng = $csvGym.Longitude
  
  # Calculate distance between two lat/long coordinates in miles (using built in .NET functions)
  $distanceInKm = [DistanceCalculator]::CalculateDistance($lat, $lng, $csvlat, $csvlng)
  $distance = [math]::Round($distanceInKm * 0.621371, 2)

  Write-Host "  * PGN: $lat,$lng"
  Write-Host "  * https://www.google.com/maps/place/$lat,$lng" -ForegroundColor DarkGray
  Write-Host "  * CSV: $csvlat,$csvlng"
  Write-Host "  * https://www.google.com/maps/place/$csvlat,$csvlng" -ForegroundColor DarkGray
  Write-Host "  * Distance: $distance miles" -ForegroundColor ($distance -gt 0.1 ? 'Red' : 'Green')

  "$gymId,`"$gymName`",$lat,$lng,$csvlat,$csvlng,$distance" | Out-File -FilePath $outputFile -Encoding utf8 -Append
}