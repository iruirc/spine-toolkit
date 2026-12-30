# Manual Checks — Change quantities in the cart

[COVERS] = 4f2a9c1

[STYLE] = brief

## Scope

Before this change a shopper could not change a quantity in the cart: they went back to the item's page and added it again. The badge on the cart icon counted rows, so two packs of one tea showed as 1.

Now every row of the cart has a **stepper**: a minus button, the quantity and a plus button, at the right end of the row under the price. It is there whenever the cart holds an item. The total and the badge follow every tap, and the badge counts items. One row holds ten items at most; at ten a new line of text under the row, "Limit 10 per item", answers one more tap on plus.

Walk four cases, about ten minutes, on the build made from [COVERS], with the app in English. Write PASS or FAIL next to each case's number in the last line of the file, and after a FAIL what you saw.

Automated tests already checked that the total adds up and that a row stops at ten items. They do not see the screen: whether the numbers change together, and whether the limit text fits, needs a person's eye.

## Preparation

### S1. A cart with Green tea

Sign in with the test account cart.tester.1; its password is on the team's test-accounts page.
Add Green tea to the cart in the quantity the case's Start names, and open the cart.

## Cases

### MC-1. The plus button raises the quantity, the total and the badge

**What it checks:** before, the cart had no plus button and the badge counted rows. Now one tap on plus must add one item, raise the total by its price and raise the badge by one.

**Start:** S1 with one Green tea.

1. Tap the plus button in the Green tea row
   → The quantity reads 2, the row price reads 9.00, and the total reads "Total 9.00"
2. Look at the badge on the cart icon
   → The badge shows 2

**Failure looks like:** the quantity reads 2 while the total still reads 4.50, or the badge still shows 1.

### MC-2. The plus button stops at ten items

**What it checks:** the limit and its text are new. A row must never go above ten items, and the text must read whole in the light and the dark theme and at the largest text size.

**Start:** S1 with nine Green tea.

**Test data:** walk the steps once per row of conditions; the last step brings the cart back to nine for the next row.

| Theme | Text size |
|---|---|
| light | default |
| dark | default |
| light | largest |

1. Tap the plus button in the Green tea row
   → The quantity reads 10, and the plus button turns grey
2. Tap the grey plus button once more
   → The quantity still reads 10, and "Limit 10 per item" appears under the row, on one line and not cut off
3. Tap the minus button in the Green tea row
   → The quantity reads 9, and the plus button is blue again

**Failure looks like:** the quantity reads 11, the plus button stays blue at 10, or the limit text wraps to a second line or ends cut off.

### MC-3. Removing the last item empties the cart

**What it checks:** before, a row could only be swiped away. Now the minus button at quantity 1 must remove it too, and the empty cart must say that it is empty.

**Start:** S1 with one Green tea.

1. Tap the minus button in the Green tea row
   → The row disappears, and "Your cart is empty" is in the middle of the screen
2. Tap the grey Checkout button under the message
   → Nothing happens; the cart stays on the screen
3. Look at the cart icon at the top right
   → The cart icon has no badge

**Failure looks like:** a row with quantity 0 stays in the cart, or the badge still shows 1.

### MC-4. Nothing broke: swiping a row away still removes it

**What it checks:** not a check of the change. Swiping a row away worked before and must work the same now that the stepper sits in the row.

**Start:** S1 with one Green tea.

1. Swipe the Green tea row to the left
   → A red Remove button appears at the right end of the row
2. Tap Remove
   → The row disappears, "Your cart is empty" is on the screen, and the cart icon has no badge

**Failure looks like:** the swipe moves nothing, or Remove leaves the row in the cart.

## Not covered

- The cart on the server agreeing with the screen: no person can read it, so no case checks it.
- Paying for the order: the checkout screen did not change in this task.

## Code references

| Case | Code |
|---|---|
| MC-1 | (cart/quantity_stepper.src:41), (cart/badge_counter.src:18) |
| MC-2 | (cart/quantity_limit.src:17), (cart/limit_label.src:12) |
| MC-3 | (cart/quantity_stepper.src:58), (cart/empty_state.src:9) |
| MC-4 | (cart/cart_row.src:33) |
| S1 | (cart/add_to_cart.src:22), (cart/cart_screen.src:14) |

**Result:** MC-1 __ · MC-2 __ · MC-3 __ · MC-4 __ — PASS, FAIL or BLOCKED each; after a FAIL or a BLOCKED, why, and the row of conditions it failed on
