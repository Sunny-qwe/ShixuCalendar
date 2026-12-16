#!/usr/bin/env python3
"""Generate a small offline catalog of mainstream calendar festivals.

Install scripts/requirements-holidays.txt into build/holiday-generator first.
Only Qingming and Western Easter need dated entries; other festivals use rules.
"""
from __future__ import annotations
import argparse
from collections import defaultdict
import json
from pathlib import Path
import shutil
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'build/holiday-generator'))
import holidays
from dateutil.easter import easter
from holidays.calendars.chinese import _ChineseLunisolar

DEST = ROOT / 'ShixuCalendar/Resources/Holidays'
FIXED = {
    '01-01': '元旦', '02-14': '情人节', '03-08': '妇女节', '03-12': '植树节',
    '04-01': '愚人节', '05-01': '劳动节', '05-04': '青年节', '06-01': '儿童节',
    '07-01': '建党节', '08-01': '建军节', '09-10': '教师节', '10-01': '国庆节',
    '10-31': '万圣节', '12-24': '平安夜', '12-25': '圣诞节',
}
LUNAR = {
    '01-01': '春节', '01-15': '元宵节', '02-02': '龙抬头', '05-05': '端午节',
    '07-07': '七夕节', '07-15': '中元节', '08-15': '中秋节', '09-09': '重阳节',
    '12-08': '腊八节', '12-23': '北方小年', '12-24': '南方小年',
}
WEEKDAYS = [
    dict(name='母亲节', month=5, weekday=7, ordinal=2),
    dict(name='父亲节', month=6, weekday=7, ordinal=3),
    dict(name='感恩节', month=11, weekday=4, ordinal=4),
]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--start', type=int, default=2020)
    parser.add_argument('--end', type=int, default=2035)
    args = parser.parse_args()
    if not 1901 <= args.start <= args.end <= 2099:
        parser.error('Qingming source supports years 1901–2099')
    dated = defaultdict(list)
    chinese = _ChineseLunisolar()
    for year in range(args.start, args.end + 1):
        qingming, estimated = chinese.qingming_date(year)
        assert not estimated
        dated[qingming.isoformat()].append('清明节')
        dated[easter(year).isoformat()].append('复活节')
    catalog = dict(schemaVersion=1, startYear=args.start, endYear=args.end,
        generatorVersion=holidays.__version__, fixed=FIXED, lunar=LUNAR, weekdays=WEEKDAYS,
        dates=dict(sorted(dated.items())))
    DEST.mkdir(parents=True, exist_ok=True)
    (DEST / 'common-holidays.json').write_text(
        json.dumps(catalog, ensure_ascii=False, indent=2) + chr(10), encoding='utf8')
    license_path = next((ROOT / 'build/holiday-generator').glob('holidays-*.dist-info/licenses/LICENSE'))
    shutil.copyfile(license_path, DEST / 'Holidays-LICENSE.txt')
    print(f'Generated 32 mainstream festival names, {sum(map(len, dated.values()))} dated entries '
          f'for {args.start}–{args.end}.')


if __name__ == '__main__':
    main()
