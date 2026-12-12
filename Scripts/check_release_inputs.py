"""Offline checks for the local StoreKit fixture and draft App Store fields."""
import csv
from decimal import Decimal
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def check_storekit():
    source = (ROOT / "MoneyApp/Services/PurchaseManager.swift").read_text()
    ids = dict(re.findall(r'static let (\w+ID) = "([^"]+)"', source))
    config = json.loads((ROOT / "Products.storekit").read_text())
    scheme = ET.parse(ROOT / "MoneyApp.xcodeproj/xcshareddata/xcschemes/MoneyApp.xcscheme")
    ref = scheme.find(".//LaunchAction/StoreKitConfigurationFileReference")
    require(ref is not None and ref.get("identifier") == "../../Products.storekit", "Check scheme fixture")
    groups = config["subscriptionGroups"]
    require(len(groups) == 1, "Check subscription grouping")
    subscriptions = groups[0]["subscriptions"]
    entries = subscriptions + config["products"]
    products = {p["productID"]: p for p in entries}
    require(len(entries) == len(products) == 4 and set(products) == set(ids.values()), "Product mismatch")
    require(products[ids["lifetimeID"]]["type"] == "NonConsumable", "Lifetime must be non-consumable")
    for key, period in (("monthlyID", "P1M"), ("yearlyID", "P1Y"), ("welcomeID", "P1Y")):
        product = products[ids[key]]
        require(product in subscriptions and product["type"] == "RecurringSubscription"
                and product["recurringSubscriptionPeriod"] == period, f"Check {key} duration")
        require(not product.get("introductoryOffer"), f"Review introductory pricing for {key}")
    prices = {key: Decimal(products[value]["displayPrice"]) for key, value in ids.items()}
    require(min(prices.values()) > 0 and prices["welcomeID"] < prices["yearlyID"], "Check fixture pricing")
    print("Local scheme and four StoreKit fixture products agree")


def check_copy():
    with (ROOT / "docs/Listing-fields.csv").open(encoding="utf-8-sig", newline="") as handle:
        rows = csv.reader(handle)
        next(rows)
        seen = set()
        for locale, _, title, n, subtitle, s, keywords, b, promo, p in rows:
            require(locale not in seen, f"Duplicate locale {locale}")
            seen.add(locale)
            for field, value, count, limit in (("title", title, n, 30), ("subtitle", subtitle, s, 30),
                                                 ("keywords", keywords.encode(), b, 100), ("promo", promo, p, 170)):
                require(0 < len(value) == int(count) <= limit, f"Check {locale} {field}")
        require(seen == {"en-US", "en-GB", "ru", "kk"}, "Check draft locales")
    print("Draft lengths passed, including keyword bytes. Kazakh is campaign copy only.")


if __name__ == "__main__":
    check_storekit()
    check_copy()
