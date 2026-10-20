import glob
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
PROBE_DIR = os.path.join(HERE, 'probe')
OUT = os.path.join(HERE, 'run', 'csv-independent-analysis.json')

# frame_index,latency_ms                                  (first visible-path build)
# frame_index,total_to_present_ms,product_work_ms,presentation_wait_ms (current build)
LEGACY_HEADER = ['frame_index', 'latency_ms']
CURRENT_HEADER = ['frame_index', 'total_to_present_ms', 'product_work_ms', 'presentation_wait_ms']


def percentile(values, fraction):
    ordered = sorted(values)
    index = min(int(len(ordered) * fraction), len(ordered) - 1)
    return ordered[index]


def stats(values):
    return {
        'count': len(values),
        'p50_ms': round(percentile(values, 0.50), 4),
        'p95_ms': round(percentile(values, 0.95), 4),
        'p99_ms': round(percentile(values, 0.99), 4),
        'min_ms': round(min(values), 4),
        'max_ms': round(max(values), 4),
        'mean_ms': round(sum(values) / len(values), 4),
    }


def read_csv(path):
    with open(path, encoding='utf-8-sig') as handle:
        header = handle.readline().strip().split(',')
        if header == CURRENT_HEADER:
            schema = 'total-work-present'
            names = ['total_to_present_ms', 'product_work_ms', 'presentation_wait_ms']
        elif header == LEGACY_HEADER:
            schema = 'total-only'
            names = ['latency_ms']
        else:
            raise AssertionError('unknown csv schema %s in %s' % (header, path))
        series = dict((name, []) for name in names)
        for line in handle:
            parts = line.strip().split(',')
            if not parts or not parts[0]:
                continue
            for offset, name in enumerate(names, start=1):
                series[name].append(float(parts[offset]))
    return schema, series


def claimed_pairs(schema, blob):
    if schema == 'total-work-present':
        return [
            ('total_p95_ms', 'total_to_present_ms', 'p95_ms'),
            ('work_p95_ms', 'product_work_ms', 'p95_ms'),
            ('presentation_p95_ms', 'presentation_wait_ms', 'p95_ms'),
            ('total_max_ms', 'total_to_present_ms', 'max_ms'),
        ]
    return [
        ('p95_ms', 'latency_ms', 'p95_ms'),
        ('max_ms', 'latency_ms', 'max_ms'),
    ]


def main():
    report = {}
    for run_dir in sorted(glob.glob(os.path.join(PROBE_DIR, '2026*'))):
        label = os.path.basename(run_dir)
        entry = {'schema': None, 'files': {}}
        for csv_path in sorted(glob.glob(os.path.join(run_dir, 'frame_latencies_*.csv'))):
            base = os.path.basename(csv_path)[len('frame_latencies_'):].split('.')[0]
            schema, series = read_csv(csv_path)
            entry['schema'] = schema
            recomputed = dict((name, stats(values)) for name, values in series.items())
            json_path = os.path.join(run_dir, 'measurement_%s.json' % base)
            claimed = None
            mismatch = []
            if os.path.exists(json_path):
                with open(json_path, encoding='utf-8-sig') as handle:
                    blob = json.load(handle)
                claimed = dict((key, blob.get(key)) for key, _series, _stat in
                               claimed_pairs(schema, blob))
                claimed['frame_count'] = blob.get('frame_count')
                claimed['paints_observed'] = blob.get('paints_observed')
                for key, series_name, stat_name in claimed_pairs(schema, blob):
                    value = recomputed[series_name][stat_name]
                    if claimed.get(key) is None or abs(float(claimed[key]) - value) > 0.05:
                        mismatch.append({'key': key, 'claimed': claimed.get(key),
                                         'recomputed': value})
                total_series = list(recomputed.values())[0]
                if abs(float(claimed.get('frame_count') or -1) - total_series['count']) > 0:
                    mismatch.append({'key': 'frame_count', 'claimed': claimed.get('frame_count'),
                                     'recomputed': total_series['count']})
            entry['files'][base] = {
                'recomputed': recomputed,
                'claimed_by_probe': claimed,
                'mismatches': mismatch,
            }
        report[label] = entry

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, 'w', encoding='utf-8') as handle:
        json.dump(report, handle, indent=2)
        handle.write('\n')
    total_mismatch = sum(len(item['mismatches'])
                         for entry in report.values() for item in entry['files'].values())
    print('runs=%d mismatching_claims=%d -> %s' % (len(report), total_mismatch, OUT))
    return 0 if total_mismatch == 0 else 1


if __name__ == '__main__':
    raise SystemExit(main())
