#!/usr/bin/env python3
"""Validate every bundled holiday record, plus known date/region regressions."""
from datetime import date
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'ShixuCalendar/Resources/Holidays'


def main():
    catalog = json.loads((DATA / 'holiday-catalog.json').read_text(encoding='utf8'))
    all_countries, entries, years = set(), 0, {}
    for year in range(catalog['startYear'], catalog['endYear'] + 1):
        snapshot = json.loads((DATA / f'world-holidays-{year}.json').read_text(encoding='utf8'))
        assert snapshot['year'] == year
        count = 0
        for day, records in snapshot['days'].items():
            date.fromisoformat(f'{year}-{day}')
            assert records
            identities = set()
            for record in records:
                assert set(record) == {'name', 'country', 'kind', 'regions'}
                assert isinstance(record['name'], str) and record['name'].strip()
                assert record['country'] in catalog['supportedCountries']
                assert record['kind'] in catalog['categories'][record['country']]
                assert record['regions'] == sorted(set(record['regions']))
                identity = (record['country'], record['name'], record['kind'])
                assert identity not in identities, f'Duplicate holiday: {year}-{day} {identity}'
                identities.add(identity)
                all_countries.add(record['country'])
                count += 1
        assert count == catalog['recordCounts'][str(year)]
        entries += count
        years[year] = snapshot['days']
    assert all_countries == set(catalog['countries'])
    assert len(all_countries) >= 240

    def has(day, country, name, regions=None):
        return any(r['country'] == country and r['name'] == name and (regions is None or r['regions'] == regions)
                   for r in years[2026][day])
    assert has('02-17', 'CN', '春节', [])
    assert has('04-05', 'CN', '清明节', [])
    assert has('06-19', 'CN', '端午节', [])
    assert has('09-25', 'CN', '中秋节', [])
    assert has('10-01', 'CN', '国庆节', [])
    assert has('04-05', 'US', '复活节', [])
    assert has('07-03', 'US', '独立日（补假）', [])
    assert has('07-04', 'US', '独立日', [])
    assert has('11-26', 'US', '感恩节', [])
    assert has('02-17', 'US', 'Mardi Gras', ['LA'])
    assert sum(r['name'] == '圣诞节' for r in years[2026]['12-25']) > 50
    rules = json.loads((DATA / 'international-days.json').read_text(encoding='utf8'))
    assert len(rules) >= 200
    for rule in rules:
        assert 1 <= rule['month'] <= 12 and rule['name']
        if 'weekday' in rule:
            assert 1 <= rule['weekday'] <= 7 and rule['ordinal'] in (-1, 1, 2, 3, 4, 5)
        else:
            date(2026, rule['month'], rule['day'])
    assert next(r for r in rules if r['name'] == '世界海事日')['ordinal'] == -1
    assert next(r for r in rules if r['name'] == '世界统计日')['interval'] == 5
    assert (DATA / 'Holidays-LICENSE.txt').is_file()
    print(f'Holiday validation passed: {len(years)} years, {len(all_countries)} countries/territories, '
          f'{entries} records, {len(rules)} international day/week rules, known-date/region regressions.')


if __name__ == '__main__':
    main()
