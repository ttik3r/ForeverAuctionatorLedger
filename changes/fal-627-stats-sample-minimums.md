---
section: fixed
---
- **Stats waits for a few finished auctions before it judges an item, an
  hour or a duration (FAL-627).**
  A single stack, or one sale among auctions still up, no longer decides it.
  - **Stop posting:** an item needs 3 auctions that sold or expired, so one
    big stack that expired no longer puts it there.
  - **Post longer and Price lower:** each side needs 3 auctions that sold or
    expired.
  - **Timing:** the best hour and day need 3 auctions that sold or expired.
  - **Durations:** the best duration needs 5 items and 3 auctions that sold
    or expired, and says so until then.
