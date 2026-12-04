# Security

Forever Auctionator Ledger runs inside the WoW: Forever client and touches the player's gold: it records
auction, mail and trade money, and its Sniper buys from the auction house after two presses.

## What counts

- Anything that makes the addon spend, post, cancel, mail or trade without the player's own press.
- Text from chat, mail, the auction house or an import string that ends up run as code.
- An import string or saved data that can erase or rewrite records without the confirmation step.
- Private data (account, character or realm names, gold) leaving the game through chat or a report.

A Lua error or a wrong number is a bug: open a normal issue for it ([CONTRIBUTING.md](CONTRIBUTING.md)).

## Reporting

Report privately, never in an issue or pull request: use **Security > Report a vulnerability** on the
repository, or message [@ttik3r](https://github.com/ttik3r) on GitHub to agree a private channel. Include
the addon version, what you did and what happened. You get an answer within 7 days; a fix ships as a
hotfix release ([docs/RELEASING.md](docs/RELEASING.md)), with credit if you want it.

## Supported versions

Only the latest release gets security fixes.
