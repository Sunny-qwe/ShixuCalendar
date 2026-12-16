#!/usr/bin/env python3
"""Generate offline world holidays. Install scripts/requirements-holidays.txt
into build/holiday-generator; iOS needs neither Python nor a network connection.
"""
from __future__ import annotations
import argparse
from collections import defaultdict
from datetime import date
import json
from pathlib import Path
import shutil
import sys
import warnings

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'build/holiday-generator'))
import holidays

DEST = ROOT / 'ShixuCalendar/Resources/Holidays'
UN_URL = 'https://www.un.org/zh/observances/list-days-weeks'
# The official index contains example-year dates for these moving observances.
MOVING = {
    '国际信息通信年轻女性日': [(4, 4, 4)],
    '世界候鸟日': [(5, 6, 2), (10, 6, 2)],
    '国际合作社日': [(7, 6, 1)],
    '世界海事日': [(9, 4, -1)],
    '世界人居日': [(10, 1, 1)],
    '世界道路交通事故受害者纪念日': [(11, 7, 3)],
    '世界哲学日': [(11, 4, 3)],
}
TRANSLATIONS = {
    "New Year's Day": '元旦', 'Chinese New Year': '春节',
    'Lunar New Year': '农历新年', "New Year's Eve": '跨年夜',
    'Christmas Day': '圣诞节', 'Christmas': '圣诞节', 'Christmas Eve': '平安夜',
    'Boxing Day': '节礼日', "Valentine's Day": '情人节', 'Halloween': '万圣节前夜',
    "All Saints' Day": '诸圣节', "All Souls' Day": '追思节',
    'Easter Sunday': '复活节', 'Easter Monday': '复活节星期一',
    'Good Friday': '耶稣受难日', 'Holy Saturday': '圣周六',
    'Whit Monday': '圣灵降临节星期一', 'Whit Sunday': '圣灵降临节',
    'Ascension Day': '耶稣升天节', 'Corpus Christi': '基督圣体节',
    'Labor Day': '劳动节', 'Labour Day': '劳动节',
    "International Workers' Day": '国际劳动节',
    'Independence Day': '独立日', 'National Day': '国庆日', 'Republic Day': '共和国日',
    'Thanksgiving Day': '感恩节', "Mother's Day": '母亲节', "Father's Day": '父亲节',
    "Children's Day": '儿童节', "International Women's Day": '国际妇女节',
    'Memorial Day': '阵亡将士纪念日', 'Veterans Day': '退伍军人节',
    'Martin Luther King Jr. Day': '马丁·路德·金纪念日',
    "Washington's Birthday": '华盛顿诞辰', 'Juneteenth National Independence Day': '六月节',
    'Columbus Day': '哥伦布日', 'Canada Day': '加拿大国庆日',
    'Australia Day': '澳大利亚国庆日', 'Bastille Day': '法国国庆日',
    'Diwali': '排灯节', 'Holi': '洒红节', 'Vesak Day': '卫塞节',
    'Eid al-Fitr': '开斋节', 'Eid al-Adha': '宰牲节',
}


def translated(name: str) -> str:
    if name in TRANSLATIONS:
        return TRANSLATIONS[name]
    if name.endswith(' (observed)'):
        base = name[:-11]
        return TRANSLATIONS.get(base, base) + '（补假）'
    return name


def refresh_un() -> None:
    from bs4 import BeautifulSoup
    import re
    from urllib.request import urlopen
    with urlopen(UN_URL, timeout=45) as response:
        soup = BeautifulSoup(response.read(), 'html.parser')
    rules, seen = [], set()
    for row in soup.select('.view-event-flat-calendar-by-property .views-row'):
        link = row.select_one('.views-field-title .field-content')
        stamp = row.select_one('.date-display-single[content]')
        if not link or not stamp:
            raise ValueError('UN index structure changed')
        name = re.sub(r'\s*\[[^]]*\]|\*', '', link.get_text(' ', strip=True)).strip()
        # Vesak differs by national calendar; country snapshots supply its dates.
        if name == '卫塞节':
            continue
        if name in MOVING:
            if name not in seen:
                for month, weekday, ordinal in MOVING[name]:
                    rules.append(dict(name=name, month=month, weekday=weekday, ordinal=ordinal))
        else:
            stamp_date = date.fromisoformat(stamp['content'][:10])
            key = (name, stamp_date.month, stamp_date.day)
            if key in seen:
                continue
            rule = dict(name=name, month=stamp_date.month, day=stamp_date.day)
            if name == '世界统计日':
                rule.update(interval=5, anchorYear=2010)
            if '周' in name:
                rule['duration'] = 7
            elif name == '缅怀第二次世界大战的所有死难者的悼念与和解的时刻':
                rule['duration'] = 2
            rules.append(rule)
            seen.add(key)
        seen.add(name)
    assert len(rules) >= 200, 'Unexpectedly incomplete UN directory'
    (DEST / 'international-days.json').write_text(json.dumps(rules, ensure_ascii=False, indent=2) + '\n', encoding='utf8')
    print(f'UN international observance rules: {len(rules)}')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--start', type=int, default=2020)
    parser.add_argument('--end', type=int, default=2035)
    parser.add_argument('--refresh-un', action='store_true')
    args = parser.parse_args()
    assert args.start <= args.end
    DEST.mkdir(parents=True, exist_ok=True)
    if args.refresh_un:
        refresh_un()
    years = list(range(args.start, args.end + 1))
    supported = holidays.list_supported_countries(include_aliases=False)
    grouped, active, categories_by_country = defaultdict(dict), set(), {}
    excluded = {'bank', 'school', 'workday'}
    with warnings.catch_warnings(record=True) as caught:
        warnings.simplefilter('always')
        for country, subdivisions in sorted(supported.items()):
            base = holidays.country_holidays(country)
            languages = base.supported_languages
            language = 'zh_CN' if 'zh_CN' in languages else 'en_US' if 'en_US' in languages else None
            categories = sorted(set(base.supported_categories) - excluded)
            categories_by_country[country] = categories
            national = set()
            for subdivision in [None, *subdivisions]:
                for category in categories:
                    calendar = holidays.country_holidays(country, subdiv=subdivision, years=years,
                        language=language, categories=[category], observed=True, expand=False)
                    for day in sorted(calendar):
                        if day.year not in years:
                            continue
                        for original_name in calendar.get_list(day):
                            name = translated(original_name)
                            identity = (country, name, category)
                            key = (day.isoformat(), *identity)
                            if subdivision is None:
                                national.add(key)
                            elif key in national:
                                continue
                            record = grouped[day.isoformat()].setdefault(identity,
                                dict(name=name, country=country, kind=category, regions=[]))
                            if subdivision is not None:
                                record['regions'].append(subdivision)
                            active.add(country)
        notices = sorted({str(w.message) for w in caught})
    counts = {}
    for year in years:
        days = {key[5:]: sorted(records.values(), key=lambda r: (r['country'] != 'CN', r['country'], r['name'], r['kind']))
                for key, records in sorted(grouped.items()) if key.startswith(str(year) + '-')}
        for records in days.values():
            for record in records:
                record['regions'] = sorted(set(record['regions']))
        counts[str(year)] = sum(map(len, days.values()))
        (DEST / f'world-holidays-{year}.json').write_text(
            json.dumps(dict(year=year, days=days), ensure_ascii=False, separators=(',', ':')) + '\n', encoding='utf8')
    metadata = dict(startYear=args.start, endYear=args.end, generatorVersion=holidays.__version__,
        countries=sorted(active), supportedCountries=sorted(supported),
        subdivisionCount=sum(map(len, supported.values())), recordCounts=counts,
        categories=categories_by_country, sources=['https://github.com/vacanza/holidays', UN_URL])
    (DEST / 'holiday-catalog.json').write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + '\n', encoding='utf8')
    license_path = next((ROOT / 'build/holiday-generator').glob('holidays-*.dist-info/licenses/LICENSE'))
    shutil.copyfile(license_path, DEST / 'Holidays-LICENSE.txt')
    (ROOT / 'build/holiday-generation-warnings.json').write_text(json.dumps(notices, ensure_ascii=False, indent=2), encoding='utf8')
    print(f'Generated {len(years)} years, {len(active)} countries/territories with records, '
          f'{sum(counts.values())} entries; {len(notices)} source notices saved in build/.')


if __name__ == '__main__':
    main()
