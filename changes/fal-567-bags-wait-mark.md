---
section: added
---
- **Mark vendor items worth waiting for in My Bags (FAL-567).**
  Adds "(wait)" to a My Bags row when the AH would pay more than the vendor.
  - It shows when the row's best way today is the vendor.
  - It needs the usual AH price to beat the vendor by the sell verdict's
    margin, after the AH cut and deposit.
  - The usual AH price is the mean of its last 60 days.
  - **Hover:** the usual AH net next to the vendor price.
  - Turn it on in Settings > Selling > Sell verdict.
  - It is off by default.
