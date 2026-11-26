$ErrorActionPreference = 'Stop'

$filename = 'D:\temp\tgg\online-offers-1218465072.json'

$onlineOffers = Get-Content $filename -Raw | ConvertFrom-Json

foreach ($onlineOffer in $onlineOffers) {
  Write-Host "Online Offer Purchase ID: $($onlineOffer.onlineOfferPurchaseId)"
  Write-Host "  Online Offer ID: $($onlineOffer.onlineOfferId)"
  Write-Host "  Name: $($onlineOffer.name)"
  Write-Host "  Price: $($onlineOffer.price.amount) $($onlineOffer.price.currency)"
  Write-Host "  Date: $($onlineOffer.validFrom) to $($onlineOffer.expiryDate)"
}

Write-Host "Total: $($onlineOffers.Count) online offers found."