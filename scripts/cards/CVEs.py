#!/usr/bin/python3
"""A script card for Frequent Finder Deck: security flaws that attackers use now.

To use it, copy this file to the Scripts folder of your FF Human vault and keep it executable.
The Deck runs it each morning, and when you press R on the card. The file name is the card's name.

The data is the "Known Exploited Vulnerabilities" list of CISA, the cyber security agency of the USA:
free, no account, no key. Each entry names its vendor and product, so the choice below is exact.
A new CVE in the big public list has no product data yet, so that list cannot be chosen from by product.
"""
import datetime
import json
import re
import sys
import urllib.request

FEED = "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json"
# The first group: the newest entries for these vendors. Change this to watch other vendors.
WATCH = ("Apple", "Linux")
WATCH_MOST = 8
# The second group: every entry that the list got in the last days, for all products.
NEW_DAYS = 7
NEW_MOST = 10
# Apple products that are not a Mac. An entry for only these is left out of the first group.
NOT_A_MAC = {"iOS", "iPadOS", "watchOS", "tvOS", "visionOS"}


def watched(entry):
    """True for an entry of a watched vendor, but not for an Apple entry that names only phones, tablets or watches."""
    if entry["vendorProject"] not in WATCH:
        return False
    products = [p for p in re.split(r",\s*|\s+and\s+", entry["product"]) if p]
    return not (entry["vendorProject"] == "Apple" and products and all(p in NOT_A_MAC for p in products))


def item(entry):
    """One list item: the link text is the flaw, and after the link come its id, the day the list got it, and a warning."""
    # The card's form allows no square or angle brackets and no backticks in the words.
    name = re.sub(r"[\[\]<>`]", "", entry["vulnerabilityName"])
    name = re.sub(r"\s+Vulnerability$", "", name).strip() or entry["cveID"]
    day = datetime.date.fromisoformat(entry["dateAdded"])
    words = [entry["cveID"], f"added {day.day} {day.strftime('%b %Y')}"]
    if entry.get("knownRansomwareCampaignUse") == "Known":
        words.append("used by ransomware")
    return f"- [{name}](https://nvd.nist.gov/vuln/detail/{entry['cveID']}) " + " · ".join(words)


def card(entries, today):
    """The whole card. `entries` is the list's "vulnerabilities"."""
    # A CVE id has letters, digits and "-" only; an entry with another id is not used in a web address.
    entries = [e for e in entries if re.fullmatch(r"CVE-\d{4}-\d+", e.get("cveID", ""))]
    entries.sort(key=lambda e: (e["dateAdded"], e["cveID"]), reverse=True)
    mine = [e for e in entries if watched(e)]
    since = (today - datetime.timedelta(days=NEW_DAYS)).isoformat()
    new = [e for e in entries if e["dateAdded"] >= since]

    lines = [f"## {' and '.join(WATCH)}: used by attackers"]
    lines += [item(e) for e in mine[:WATCH_MOST]] or ["Nothing found."]
    lines += ["", f"## New in the last {NEW_DAYS} days: all products"]
    lines += [item(e) for e in new[:NEW_MOST]] or ["Nothing new."]
    if len(new) > NEW_MOST:
        lines.append(f"And {len(new) - NEW_MOST} more.")
    return "\n".join(lines)


def check():
    """`CVEs.py --check` tests the card's form with made-up entries, with no network."""
    def entry(cve, day, vendor, product, name, ransom="Unknown"):
        return {"cveID": cve, "dateAdded": day, "vendorProject": vendor, "product": product,
                "vulnerabilityName": name, "knownRansomwareCampaignUse": ransom}
    entries = [
        entry("CVE-2026-1", "2026-11-27", "OSGeo", "GeoServer", "OSGeo GeoServer XML Injection Vulnerability", "Known"),
        entry("CVE-2026-2", "2026-11-04", "Apple", "Multiple Products", "Apple Multiple Products [x] Improper Authentication Vulnerability"),
        entry("CVE-2026-3", "2026-10-28", "Linux", "Kernel", "Linux Kernel Race Condition Vulnerability"),
        entry("CVE-2026-4", "2026-11-26", "Apple", "iOS and iPadOS", "Apple iOS Out-of-Bounds Write Vulnerability"),
        entry("CVE-2026-5", "2026-11-25", "Apple", "iOS, iPadOS, and macOS", "Apple Kernel Type Confusion Vulnerability"),
        entry("x](file:///etc)", "2026-11-28", "Apple", "macOS", "A bad id"),
    ]
    text = card(entries, datetime.date(2026, 11, 29))
    assert text == """## Apple and Linux: used by attackers
- [Apple Kernel Type Confusion](https://nvd.nist.gov/vuln/detail/CVE-2026-5) CVE-2026-5 · added 25 Nov 2026
- [Apple Multiple Products x Improper Authentication](https://nvd.nist.gov/vuln/detail/CVE-2026-2) CVE-2026-2 · added 4 Nov 2026
- [Linux Kernel Race Condition](https://nvd.nist.gov/vuln/detail/CVE-2026-3) CVE-2026-3 · added 28 Oct 2026

## New in the last 7 days: all products
- [OSGeo GeoServer XML Injection](https://nvd.nist.gov/vuln/detail/CVE-2026-1) CVE-2026-1 · added 27 Nov 2026 · used by ransomware
- [Apple iOS Out-of-Bounds Write](https://nvd.nist.gov/vuln/detail/CVE-2026-4) CVE-2026-4 · added 26 Nov 2026
- [Apple Kernel Type Confusion](https://nvd.nist.gov/vuln/detail/CVE-2026-5) CVE-2026-5 · added 25 Nov 2026""", text
    assert card([], datetime.date(2026, 11, 29)).endswith("Nothing found.\n\n## New in the last 7 days: all products\nNothing new.")
    print("ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        check()
    else:
        with urllib.request.urlopen(FEED, timeout=60) as reply:
            print(card(json.load(reply)["vulnerabilities"], datetime.date.today()))
