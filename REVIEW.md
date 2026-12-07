# Review: Add the Delivered button (Flutter)

Hi Kwesi, thanks for this. You've spotted the right problems: bad signal, couriers who need to see their tap worked, and a list that goes stale. The fixes need to change, though, because each one, as written, can lose a delivery or record the wrong money. The courier log from Thursday shows most of these happening on a real phone. Here are the five that matter most, worst first.

**Problems 1 to 4 block the merge. Problem 5 should be fixed in this PR as well, but would not block it on its own.**

## 1. The app records money the courier never entered, and can lose the delivery (blocks)

`deliver(d)` sends `d.amount` as `cashCollected`. The courier is never asked what they collected, so the app reports the full amount every time. That is exactly the "forgot to write it down, or rounded it" problem Hannah wants to stop, now hidden by software. For a paid delivery it sends the order total instead of 0, so the server refuses it.

The row is also removed *before* we know the server accepted it. If all five tries fail, the courier sees "Error" and the delivery is gone from the list: nothing on the phone remembers it, and nothing will retry it. In the log, delivery 33 is "removed from the screen" with the message "Error".

**Do instead:** ask for the cash on a cash delivery and send 0 for a paid one. Check it against the amount due before sending. Save the completion on the phone first and show it as "Delivered, waiting to send" until the server confirms. A failure should be a message the courier can act on, never a silent removal.

## 2. The retries are not safe, and they turn a success into an error (blocks)

The loop sends the same POST up to five times with no `Idempotency-Key` and no pause. It also swallows every exception (`catch (e) {}`) and treats any answer other than 200 as failure. That is what happened to delivery 33 at 15:12: the first try got no answer after 30s, but the server *had* recorded it. Tries 2 to 5 then came back 409 (already delivered), and the courier was told "Error" for a delivery the customer had signed for.

**Do instead:** create one idempotency key when the courier taps and send it on every retry; the API notes say the server will then record it once. Wait between tries, longer each time, and respect `Retry-After` on 429/503. Treat 4xx answers as final, with a specific message for each (cash mismatch, reassigned, already delivered), rather than retrying them.

## 3. Only the first 25 deliveries are ever shown (blocks)

`?limit=50&page=1` doesn't match the API. `limit` is capped at 25, and paging uses `after` with the `next` value from the previous answer. There is no `page`. Couriers have 40 to 60 drops, so most of their day never appears. Follow `next` until it is null.

## 4. One unexpected value blanks the whole list (blocks)

`amount = j['amount'] as double` throws on `40` (Dart decodes whole numbers as `int`) and on `"110.00"` (orders from the Instagram tool send strings). One bad item makes the whole `fetchDeliveries` fail, and the screen goes blank. That is the 15:07 error in the log and the "blank screen from about 3pm" Hannah describes: in the afternoon the first 25 deliveries start to include Instagram orders. `phone` can also be null on the live platform.

**Do instead:** parse defensively: `(j['amount'] as num)`, or accept a string too. Store money as integer pence, so £113.25 never becomes 113.2499. A delivery you cannot read should be shown as "call the office", not crash the list. Also, `DateTime.now().toIso8601String()` has no time zone, so the server cannot tell what time you mean. Use `.toUtc()`.

## 5. Reloading every 2 seconds costs couriers money, and the screen has no loading, empty or error state

Couriers are on pay-as-you-go data. A full reload every 2 seconds is about 1,800 requests an hour per courier, and it fights with the optimistic removal: a reload can put back a row you just removed. The timer is never cancelled, so it keeps running (and calls `setState`) after the page is closed. `fetchDeliveries` also ignores the status code, so a 401 or 503 becomes a confusing crash instead of "No signal, pull to retry".

**Do instead:** load on open and on pull-to-refresh, and when the app comes back after a few minutes. Cancel the timer in `dispose()`. Show a spinner, "No deliveries today", and an error with a Try again button.

## Smaller things worth fixing while you're in there

- `print(res.body)` writes every customer's name and phone number to the phone's log. That is personal data, and logs get shared; the excerpt Hannah sent had to be cleaned by hand.
- The fixed 14px font ignores the large-text setting that several older couriers use. Let text scale, and make the layout wrap instead.
- The test waits 3 real seconds and calls the real network, so it is slow and flaky, and it does not test the button at all. Use `MockClient` from `package:http/testing.dart` and test the paths that matter: wrong cash refused, double tap sends one request, a failed send is kept.
- A double tap on Delivered calls `deliver` twice. `remove(d)` hides that on screen, but two POSTs go out. Disable the button while it works, and make the saving step ignore a second tap for the same delivery.
- The base URL and token are constants. Read them from `--dart-define`, so the same code can point at the emulator, a phone on Wi-Fi, or the live API.

Happy to pair on the outbox part if useful. It is the piece that makes all of the above hang together.
