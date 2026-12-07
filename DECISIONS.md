# Decisions

## What I found on the "real" API

I ran `node courier-server.js --real`, used the app the way a courier would on an emulator (scrolled the list, opened deliveries, completed cash and paid deliveries, stopped the server mid-delivery, killed the app, brought the server back), and probed the API directly with scripts to repeat things many times. I did not unpack the mock's source.

| # | What happens | Why it matters |
|---|---|---|
| 1 | Instagram orders send `amount` as a string (`"110.00"`) in the list, but as a number in the detail. | A strict parser crashes the whole list. This is the 3pm blank screen in the courier's log (see REPLY.md). |
| 2 | Instagram orders send `scheduledAt` without a time zone (`2026-12-07T11:30:00`), and some are dated the day before. | Times can be off by an hour in summer; an "earlier day" delivery could be hidden by a "today only" filter. |
| 3 | Some customers have `phone: null`. | A call button that assumes a number breaks. |
| 4 | There is a `failed` status that the API notes do not mention. | Must not be treated as "to deliver" or crash. |
| 5 | Completing sometimes answers `503 unavailable` or `429 slow_down` with `Retry-After: 3`. | One try and an "Error" message loses deliveries. |
| 6 | Completing sometimes records the delivery but the answer never arrives. Retrying with the **same** `Idempotency-Key` returns 200; with a new key (or none) it returns `409 already_delivered`. | Without a key, a delivery that went through looks like a failure. This is delivery 33 in the courier's log. |
| 7 | `409 reassigned` ("This delivery now belongs to another courier"). | The courier may be about to hand over a parcel they should not. |
| 8 | Some requests take about 20 seconds. | A short timeout turns slow into "failed". |
| 9 | The server accepts any `deliveredAt`, including a date in 2025. | Phones with the wrong date (Marcus's email) would record the wrong delivery time. |
| 10 | Delivery notes contain gate codes. | Sensitive to keep on a phone. |

Paging itself (`after`/`next`) was stable across 25 full scans: always 60 unique deliveries. I did not see a 401 or new deliveries appearing during the day.

## What I decided, and why

**A Delivered tap is saved on the phone before anything is sent.** The tap goes into an outbox in phone storage with its cash, the delivery time and an idempotency key made once at the tap. It is sent in tap order, and retried with the same key, with backoff and honouring `Retry-After`, after loss of signal, a timeout, 429 or 503, and when the app reopens. This covers the dead zones, the lost answers (#6) and double taps together: the same key means the server records it once. Tested, including the app being killed while offline.

**Definite refusals are shown, never dropped.** `cash_mismatch`, `already_delivered` (with a key we had not used), `reassigned`, 404 and other 422s mark the delivery "Needs attention" with a plain message and what to do: enter the cash again, or tell the office. An `already_delivered` we did not cause means our cash was *not* recorded, so the courier is told to report it.

**Cash is checked on the phone and by the server.** The courier types the cash they collected; a wrong amount is refused immediately (it works without signal) with the difference ("£2.50 short") and what to do if the customer cannot pay. The server stays the authority: if it disagrees, the courier sees it. Money is whole pence, so £113.25 is never 113.24999. A delivery whose amount or payment mode we cannot read cannot be completed in the app ("call the office"): we never guess what to collect.

**The delivery time is corrected for wrong phone clocks** using the server's `Date` header (#9). Tested with a phone three days off.

**Read the data tolerantly.** Amounts as numbers or strings, a missing phone, unknown statuses and times without a zone (read as the phone's local time, which is London for these couriers) do not break the list. Deliveries from an earlier day are shown with a label rather than hidden, because hiding one could lose it.

**Loading, empty and error states.** Spinner on first load; "No deliveries today" when the list is empty; a full error screen with Try again when there is nothing to show; otherwise the list stays visible with a banner ("No signal… last updated 11:32"). A banner counts deliveries waiting to send.

**Use little data and keep little on the phone.** No polling: the list loads at start, on pull-to-refresh, and on return to the app after 5 minutes; the detail (notes, cash due) only when a delivery is opened. The saved list is kept only for the same day and leaves out customers' phone numbers and notes (Tomasz's point); the outbox holds ids, amounts and times only.

**Built for the couriers' phones.** High contrast for daylight, buttons at least 56px tall for gloves and cracked screens, and text follows the phone's large-text setting (no fixed small fonts). It runs on Android 7 and newer (Flutter's default minimum, SDK 24; the Moto G7 Play in the log is Android 10). Built per phone type (`--split-per-abi`), the release APK is 15 to 19 MB; the all-in-one APK is 49 MB, which matters on pay-as-you-go data.

**The list appears only when all pages are in.** A partial list can look complete and make a courier think they are done. The cost: on a slow page the first load can take 20 seconds (I saw this). Next I would show "Loaded 25 of …" while the rest arrive.

## What I left out, and why

- **Map and route, new-delivery notifications, iPhone build for Hannah.** Valuable, but none of them stops money or deliveries going missing, and notifications need a push service and backend work. An owner's view is better as a web page than a courier app on her iPhone.
- **"Customer not home" (Marcus).** The API has no way to record it. Making something up in the app would put data nowhere. It is my first question below.
- **Sign-in and per-courier tokens.** The demo token is built into the app. Before real use, each courier needs their own token that the office can revoke when a phone is lost.
- **Encrypting stored data.** What stays on the phone is minimised instead; encryption is the next step if Kerbwise wants notes available offline.
- **Instagram-like branding.** I went for bold and clean (black, white, one accent) without copying Instagram's look; I need Kerbwise's real brand colours and logo.
- **Crash reporting, release signing, HTTPS.** Needed before the APK goes to couriers; out of scope against a local mock.

## What I would ask Kerbwise

1. **Marcus:** when the customer is not home or will not pay, what should happen to the parcel and the delivery? Can the API record "attempted / not home" with a reason?
2. **Tomasz:** can the Instagram integration send `amount` as a number and `scheduledAt` with a time zone, like the website orders? Until then, are zone-less times London time?
3. **Hannah/Marcus:** should deliveries dated an earlier day be on today's list? Today they are shown with a label.
4. **Tomasz:** can `cashDue` ever differ from `amount` (deposits, part payments, refunds)? The app trusts `cashDue` when it has it.
5. **Marcus:** when a customer pays a different amount (no change, a discount agreed with the shop), what should the courier do? The app currently says "do not hand over; call the office", and needs the office's number to put in the app.
6. **Tomasz:** when a delivery is reassigned, who has the parcel? Should the app warn the courier sooner (when the list refreshes) rather than only on completion?
7. **Tomasz:** could customers be called through a masked number, so that real numbers never reach couriers' phones?
8. **Tomasz:** idempotency keys last 24 hours. A phone left off overnight would retry after that; is `409 already_delivered` then the expected answer, and is there a way for the office to see outstanding completions?
9. **Hannah:** who checks the cash each courier brings back at the end of the day? A daily summary in the app ("you collected £1,240 today") would help both sides.
