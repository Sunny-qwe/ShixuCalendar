#!/usr/bin/env python3
"""Validate the small, explicit festival list and its dated exceptions."""
from datetime import date
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "ShixuCalendar/Resources/Holidays"


def main():
    catalog = json.loads((DATA / "common-holidays.json").read_text(encoding="utf8"))
    assert set(catalog) == {"schemaVersion", "startYear", "endYear", "generatorVersion",
                            "fixed", "lunar", "weekdays", "dates"}
    assert catalog["schemaVersion"] == 1
    assert (catalog["startYear"], catalog["endYear"]) == (2020, 2035)
    assert catalog["generatorVersion"]

    expected_fixed = {
        "01-01": "元旦", "02-14": "情人节", "03-08": "妇女节",
        "03-12": "植树节", "04-01": "愚人节", "05-01": "劳动节",
        "05-04": "青年节", "06-01": "儿童节", "07-01": "建党节",
        "08-01": "建军节", "09-10": "教师节", "10-01": "国庆节",
        "10-31": "万圣节", "12-24": "平安夜", "12-25": "圣诞节",
    }
    expected_lunar = {
        "01-01": "春节", "01-15": "元宵节", "02-02": "龙抬头",
        "05-05": "端午节", "07-07": "七夕节", "07-15": "中元节",
        "08-15": "中秋节", "09-09": "重阳节", "12-08": "腊八节",
        "12-23": "北方小年", "12-24": "南方小年",
    }
    assert catalog["fixed"] == expected_fixed
    assert catalog["lunar"] == expected_lunar
    for key in catalog["fixed"]:
        date.fromisoformat(f"2026-{key}")
    for key in catalog["lunar"]:
        month, day = map(int, key.split("-"))
        assert 1 <= month <= 12 and 1 <= day <= 30

    expected_weekdays = [
        {"name": "母亲节", "month": 5, "weekday": 7, "ordinal": 2},
        {"name": "父亲节", "month": 6, "weekday": 7, "ordinal": 3},
        {"name": "感恩节", "month": 11, "weekday": 4, "ordinal": 4},
    ]
    assert catalog["weekdays"] == expected_weekdays
    years = {year: [] for year in range(catalog["startYear"], catalog["endYear"] + 1)}
    for key, names in catalog["dates"].items():
        day = date.fromisoformat(key)
        assert day.year in years
        assert names and len(set(names)) == len(names)
        assert set(names) <= {"清明节", "复活节"}
        if "清明节" in names:
            assert day.month == 4 and day.day in (4, 5, 6)
        if "复活节" in names:
            assert day.weekday() == 6
            assert date(day.year, 3, 22) <= day <= date(day.year, 4, 25)
        years[day.year].extend(names)
    for year, names in years.items():
        assert sorted(names) == ["复活节", "清明节"], f"Missing or repeated festival in {year}"
    assert catalog["dates"]["2024-04-04"] == ["清明节"]
    assert catalog["dates"]["2025-04-04"] == ["清明节"]
    assert set(catalog["dates"]["2026-04-05"]) == {"清明节", "复活节"}
    assert catalog["dates"]["2027-03-28"] == ["复活节"]

    names = (list(catalog["fixed"].values()) + list(catalog["lunar"].values())
             + [rule["name"] for rule in catalog["weekdays"]] + ["清明节", "复活节", "除夕"])
    assert len(names) == len(set(names)) == 32
    assert set(path.name for path in DATA.glob("*.json")) == {"common-holidays.json"}
    assert (DATA / "Holidays-LICENSE.txt").is_file()
    print(f"Holiday validation passed: {len(names)} common festivals, "
          f"{len(years)} years of Qingming/Easter dates, no regional or international-day catalogs.")


if __name__ == "__main__":
    main()
