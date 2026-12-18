#!/usr/bin/env python3
"""Generate a small offline catalog of mainstream calendar festivals.

Install scripts/requirements-holidays.txt into build/holiday-generator first.
Only Qingming and Easter-related festivals need dated entries; other festivals use rules.
"""
from __future__ import annotations
import argparse
from collections import defaultdict
from datetime import timedelta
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
    '01-01': '元旦', '01-10': '中国人民警察节', '02-14': '情人节', '03-08': '妇女节',
    '03-12': '植树节', '03-14': '白色情人节', '03-15': '消费者权益日', '03-17': '圣帕特里克节',
    '04-01': '愚人节', '04-07': '世界卫生日', '04-22': '世界地球日', '04-23': '世界读书日',
    '05-01': '劳动节', '05-04': '青年节', '05-08': '世界红十字日', '05-12': '护士节',
    '05-20': '520表白日', '06-01': '儿童节', '06-05': '世界环境日', '06-14': '世界献血者日',
    '07-01': '建党节', '07-04': '美国独立日', '07-14': '法国国庆日', '08-01': '建军节',
    '08-08': '全民健身日', '08-19': '中国医师节', '09-03': '抗战胜利纪念日', '09-10': '教师节',
    '09-18': '九一八纪念日', '09-21': '国际和平日', '09-30': '烈士纪念日', '10-01': '国庆节',
    '10-03': '德国统一日', '10-16': '世界粮食日', '10-24': '联合国日', '10-31': '万圣节',
    '11-08': '中国记者节', '11-09': '消防宣传日', '11-11': '光棍节', '12-01': '世界艾滋病日',
    '12-04': '国家宪法日', '12-13': '国家公祭日', '12-24': '平安夜', '12-25': '圣诞节',
    '12-26': '节礼日', '12-31': '跨年夜',
}
LUNAR = {
    '01-01': '春节', '01-05': '破五节', '01-15': '元宵节', '02-02': '龙抬头', '04-08': '佛诞节',
    '05-05': '端午节', '06-24': '火把节', '07-07': '七夕节', '07-15': '中元节',
    '08-15': '中秋节', '09-09': '重阳节', '12-08': '腊八节', '12-23': '北方小年',
    '12-24': '南方小年',
}
WEEKDAYS = [
    dict(name='马丁·路德·金日', month=1, weekday=1, ordinal=3),
    dict(name='母亲节', month=5, weekday=7, ordinal=2),
    dict(name='父亲节', month=6, weekday=7, ordinal=3),
    dict(name='美国劳动节', month=9, weekday=1, ordinal=1),
    dict(name='感恩节', month=11, weekday=4, ordinal=4),
    dict(name='黑色星期五', month=11, weekday=5, ordinal=4),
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
        easter_day = easter(year)
        dated[(easter_day - timedelta(days=2)).isoformat()].append('耶稣受难日')
        dated[easter_day.isoformat()].append('复活节')
        dated[(easter_day + timedelta(days=1)).isoformat()].append('复活节星期一')
        dongzhi, dongzhi_estimated = chinese.winter_solstice_date(year)
        assert not dongzhi_estimated
        dated[dongzhi.isoformat()].append('冬至')
    catalog = dict(schemaVersion=1, startYear=args.start, endYear=args.end,
        generatorVersion=holidays.__version__, fixed=FIXED, lunar=LUNAR, weekdays=WEEKDAYS,
        dates=dict(sorted(dated.items())))
    DEST.mkdir(parents=True, exist_ok=True)
    (DEST / 'common-holidays.json').write_text(
        json.dumps(catalog, ensure_ascii=False, indent=2) + chr(10), encoding='utf8')
    license_path = next((ROOT / 'build/holiday-generator').glob('holidays-*.dist-info/licenses/LICENSE'))
    shutil.copyfile(license_path, DEST / 'Holidays-LICENSE.txt')
    total_names = len(FIXED) + len(LUNAR) + len(WEEKDAYS) + 6  # 清明节, 复活节, 耶稣受难日, 复活节星期一, 冬至, 除夕
    print(f'Generated {total_names} mainstream festival names, {sum(map(len, dated.values()))} dated entries '
          f'for {args.start}–{args.end}.')


if __name__ == '__main__':
    main()
