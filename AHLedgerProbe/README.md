# AHLedgerProbe

One-off in-game probes for WoW: Forever (Interface 16001). Settles open questions before the real AH Ledger addon is built. Every result goes to the SavedVariables file; `/ahlprobe dump` prints the last 20.

## Install

Copy the `AHLedgerProbe` folder into the Forever client's Interface/AddOns folder, then start the game and enable it on the character select addon list.

## Test script

1. Log in and run `/ahlprobe api`.
2. Open the auction house. Post one non-stackable item (gear) and one stackable item or commodity (cloth, herb). Note the deposit shown in the UI.
3. Cancel one of your auctions.
4. Buy one cheap item and one cheap commodity.
5. Open your mailbox. Run `/ahlprobe mail` after each type of mail has arrived: sale, expired, cancelled and purchase. Wait for them if needed. Run it again after opening the mail items.
6. Run `/ahlprobe dump` to check entries were logged, then `/reload`.
7. Send the file `WTF/Account/<ACCOUNT>/SavedVariables/AHLedgerProbe.lua`.

Commands: `/ahlprobe api | mail | dump | clear`.
