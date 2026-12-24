# Liquidity-aware levelling

This fork adds auction demand and alternative ways to sell the products of a levelling route to [SkillUp Forever](https://github.com/cjber/skillup-forever). It retains the existing profession window, training and pattern fees, recipe pins and exclusions, skill-up probabilities, Working Overtime, route confidence, and Auctionator shopping lists. The original author is cjber. The modified sources are provided under [GPL-3.0-or-later](LICENSE), with [third-party notices](THIRD_PARTY.md).

## What the estimate means

Auctionator or the chosen existing price provider still prices purchases. In liquidity mode, listing prices use the configured commission. Selecting **Region sale average if higher** uses TSM's reported regional sale average for the auction option. This average combines some sale and purchase observations and is used as reported. **Don't count it** in the original price setting disables proceeds. Other legacy resale choices use the selected listing provider in liquidity mode. Turn **Consider market liquidity** off to use the original resale rules.

TSM's rate measures successful listings and its daily volume estimates sales in the region. Both are filters. If enabled, the batch cap is the floor of daily sold × estimated market share × days to sell. With 20 daily sales, a 20% share and three days, the route credits auction prices for up to 12 items. A 30-item batch sends the other 18 to the best enabled alternative. Cindercloth Vest at an 11% sale rate falls below the default 30% threshold. All 22 vests can still have vendor or disenchant value.

Regional sales may differ substantially from EU PvP Horde demand. TSM's optional DBNumAuctions count is from its most recent realm data. Auctionator supplies observed prices and shopping lists through its public API. The demand formula excludes competing listings, deposits and relisting time. If the user permits missing sales data and there is no daily volume, there is no volume cap. A reported zero rules out auction credit.

During recipe selection, the planner prices auction revenue against the demand remaining after earlier picks. Training comparisons also value reused direct inputs. Final proceeds are calculated from the budgeted quantities after the route allocates intermediate outputs to later steps, including subcrafts that consume them. The original planner remains greedy. The projected remaining route is recalculated when its inputs change or you choose **Replan**. It has no history of items already sold or listed. It excludes incidental surplus from intermediate-only subcrafts.

Disenchant value uses TSM **Destroy** for uncommon, rare and epic gear when Enchanting is present. TSM weights expected material quantities by their prices. Auctionator's expected material price is a fallback. The commission applies once to those estimates. They assume the provider's material values are gross. The inspected public APIs expose an estimate and the player's profession, but do not expose an authoritative Forever disenchantability flag or required rank for every theoretical craft. Check the actual item before disenchanting. Disenchant Forever's private tables remain independent and the two addons can run alongside each other.

Recipe tooltips display sales statistics and per-craft proceeds. Hover a route step for quantities by resale method and the cost of the step. Hover the route's net-expenses line for all proceeds, expenses and any liquidity warning.

## Keep a route between logins

On the Route page, choose **Lock plan** to save the current target and recipe order for this character and profession. After login, the saved route resumes from your current skill. Craft counts, shopping requirements and prices use current information. If a saved recipe becomes unavailable, the route shows a message and keeps the saved selection.

Choose **Forget plan** to clear the saved route and immediately calculate another with the current settings. When choosing recipes, the planner gives extra weight to the reagents you already hold. It can use those copies even before it learns a purchase price, and it switches recipes when those copies run out and another recipe is cheaper.

## Settings

Open **Settings → AddOns → SkillUp Forever → Market and liquidity**.

| Setting | Default |
| --- | ---: |
| Consider market liquidity | On |
| Minimum region sale rate | 30% |
| Minimum region daily sold | 10 |
| Limit batch size by estimated demand | On |
| Maximum estimated days to sell | 3 |
| Estimated market share | 20% |
| Ignore auction resale without sales data | On |
| Fall back to vendor sell price | On |
| Consider disenchant value | On |
| Auction house commission | 5% |

## Install on Windows

1. Close the Forever client and download the installable ZIP from the fork's [GitHub Releases](https://github.com/async-pizza/skillup-forever/releases). GitHub's automatic source archives are for development.
2. From the fork checkout, run the installer with the ZIP and your Forever client's `Interface/AddOns` directory. The script stages and checks the package first, then moves the existing `SkillUpForever` into a backup directory outside `AddOns`. It uses the original addon directory and SavedVariables name. Use only one copy in `AddOns`.

   ```powershell
   ./tools/Install-Fork.ps1 -Archive './.release/SkillUpForever-1.24.0-liquidity.1.zip' -AddOns '<WoW>/_forever_/Interface/AddOns'
   ```

3. Start the game and open the desired profession. For Lua-only edits, use `/reload`. Restart the client after changing the TOC or the list of addon files.

The ZIP embeds pinned ForeverCore. Auctionator, TSM with AppHelper and TSM Desktop data, Disenchant Forever, and Syndicator are separate optional addons. Disable automatic updates of this installed SkillUp folder in any addon manager that could replace it. To restore the original build, close WoW, move the modified folder outside `AddOns`, and move the backed-up folder back as `SkillUpForever`. SavedVariables are stored under the game's `WTF` directory and the installer leaves them in place.

## Build and update the fork

In the fork checkout, obtain the ForeverCore version listed in `tools/forever-core.txt`. Build uses the original package manifest and embedder and checks the staged addon before producing the ZIP.

```powershell
$coreTag = (Get-Content tools/forever-core.txt -Raw).Trim()
git clone --branch $coreTag --depth 1 https://github.com/cjber/forever-core.git forever-core
python -X utf8 -m tools.build_fork --version 1.24.0-liquidity.1
```

For development, a Windows junction named `SkillUpForever` can point to the source checkout if the exact pinned standalone ForeverCore is also installed. Keep any prior addon folder outside `AddOns`. The built ZIP is the supported layout for ordinary local installation.

To pick up upstream changes, use `git fetch upstream --tags` from the checkout. Merge `upstream/main` on a branch based on the fork's `main`, test and build there, and integrate through the fork. `origin` is the fork and `upstream` is the original repository. Keep the upstream release job restricted to its original repository. The fork's **Liquidity fork release** workflow takes a version from `main` and creates a GitHub Release from the verified ZIP.
