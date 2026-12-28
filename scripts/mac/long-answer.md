Three invoices are open, and one is late. Here is all I found.

## Three invoices are open

The **newest** one is from `Acme GmbH`, and it is *four days* late. Pay it first:

1. Open **Mail** and find the invoice
   - the number is `2026-118`
   - the sum is in euros
2. Pay it in your bank
3. Tell Ann

| Firm | Sum | Due |
|:-----|----:|:---:|
| Acme GmbH | 84.20 | **23 Dec** |
| Blue Whale Ltd | 1,240.00 | 4 Jan |

> Please pay within 14 days, and quote the number.

```swift
let sum = invoices.map(\.total).reduce(0, +)
print(sum) // 1324.2
```

### And then
- [x] scan the letters
- [ ] ask for a receipt

That is everything on the page.
