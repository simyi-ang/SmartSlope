"""Train a gradient-boosted tree (GBDT) 10-minute tilt forecaster and export it as JSON for the twin and Flutter.

Same data handling as train_mlr.py (same flags), so MLR and GBDT are compared on the SAME pairs and the SAME
chronological hold-out. The model learns the 10-minute CHANGE in tilt (non-linear tipping points such as
"wet soil AND heavy rain"), and is only worth activating if it beats BOTH the no-change baseline and the MLR.

Example (Mendeley dataset, as in ai_training/mendeley/README.md):
  py python/train_gbdt.py Raw_Sensor_Data_Landslide_Monitoring.xlsx --sheet RawData --timeseries --group Name ^
     --tilt-from-xy "Rotation X,Rotation Y" ^
     --rename "Date=created_at,Soil20cm=soil_pct,Raindrop=rain_pct,Vibration=vib_last_60s" --max-change 3 ^
     --output web/engineering/models/gbdt_model.json

Output JSON (read by web/engineering/models.js and lib/advanced_models.dart):
  {features, target:'delta', init, lr, trees:[{f,t,l,r,v}], mae, rmse, baseline_*, mlr_*, beats_baseline, beats_mlr}
"""
import argparse, json, pathlib, sys
from datetime import datetime, timezone

import numpy as np
import pandas as pd
from sklearn.ensemble import GradientBoostingRegressor
from sklearn.linear_model import LinearRegression
from sklearn.metrics import mean_absolute_error, mean_squared_error

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from train_mlr import FEATURES, TARGET, pairs_from_timeseries  # noqa: E402  (same pairing rules as the MLR)


def load(args, p):
    if args.csv.lower().endswith(('.xlsx', '.xls')):
        df = pd.read_excel(args.csv, sheet_name=int(args.sheet) if str(args.sheet).isdigit() else args.sheet)
    else:
        df = pd.read_csv(args.csv)
    if args.rename:
        df = df.rename(columns=dict(kv.split('=', 1) for kv in args.rename.split(',') if '=' in kv))
    if args.tilt_from_xy:
        cx, cy = [c.strip() for c in args.tilt_from_xy.split(',')]
        df['tilt_deg'] = np.hypot(pd.to_numeric(df[cx], errors='coerce'), pd.to_numeric(df[cy], errors='coerce'))
    for kv in filter(None, args.fill.split(',')):
        col, val = kv.split('=', 1); df[col.strip()] = float(val)
    if args.timeseries:
        df = pairs_from_timeseries(df, p, args.group)
    required = FEATURES + [TARGET, 'started_at']
    missing = sorted(set(required) - set(df.columns))
    if missing: p.error('Data is missing: ' + ', '.join(missing))
    df['started_at'] = pd.to_datetime(df['started_at'], errors='coerce', utc=True)
    for c in FEATURES + [TARGET]: df[c] = pd.to_numeric(df[c], errors='coerce')
    df = df.dropna(subset=required).sort_values('started_at')
    df = df[(df.soil_pct.between(0, 100)) & (df.rain_pct.between(0, 100)) & (df.tilt_t0_deg.between(-90, 90)) &
            (df[TARGET].between(-90, 90)) & (df.vib_last_60s >= 0)]
    if args.max_change is not None:
        df = df[(df[TARGET] - df['tilt_t0_deg']).abs() <= args.max_change]
    if len(df) < 50: p.error(f'Need >= 50 pairs for a tree model; found {len(df)}')
    return df


def export_trees(model):
    trees = []
    for est in model.estimators_[:, 0]:
        t = est.tree_
        trees.append({'f': [int(x) if x >= 0 else 0 for x in t.feature], 't': [round(float(x), 6) for x in t.threshold],
                      'l': [int(x) for x in t.children_left], 'r': [int(x) for x in t.children_right],
                      'v': [round(float(x[0][0]), 8) for x in t.value]})
    return trees


def predict_json(m, X):
    """Re-implementation of the browser/Dart evaluator – used to prove the export matches sklearn."""
    out = []
    for row in X:
        s = m['init']
        for tr in m['trees']:
            i = 0
            while tr['l'][i] != -1:
                i = tr['l'][i] if row[tr['f'][i]] <= tr['t'][i] else tr['r'][i]
            s += m['lr'] * tr['v'][i]
        out.append(s)
    return np.array(out)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument('csv'); p.add_argument('--output', default='web/engineering/models/gbdt_model.json')
    p.add_argument('--version', default='gbdt-v1'); p.add_argument('--source', default='SmartSlope data')
    p.add_argument('--timeseries', action='store_true'); p.add_argument('--rename', default='')
    p.add_argument('--fill', default=''); p.add_argument('--sheet', default=0)
    p.add_argument('--max-change', type=float); p.add_argument('--group'); p.add_argument('--tilt-from-xy')
    p.add_argument('--trees', type=int, default=150); p.add_argument('--depth', type=int, default=3); p.add_argument('--lr', type=float, default=0.05)
    args = p.parse_args()

    df = load(args, p)
    cut = int(len(df) * .8); train, test = df.iloc[:cut], df.iloc[cut:]
    Xtr, Xte = train[FEATURES].to_numpy(float), test[FEATURES].to_numpy(float)
    ytr = (train[TARGET] - train['tilt_t0_deg']).to_numpy(float)
    y = test[TARGET].to_numpy(float); base = test['tilt_t0_deg'].to_numpy(float)

    g = GradientBoostingRegressor(n_estimators=args.trees, max_depth=args.depth, learning_rate=args.lr, subsample=0.8,
                                  min_samples_leaf=20, random_state=7).fit(Xtr, ytr)
    pred = base + g.predict(Xte)
    lin_cols = [f for f in FEATURES if f != 'tilt_t0_deg']
    mlr = LinearRegression().fit(train[lin_cols], ytr); pmlr = base + mlr.predict(test[lin_cols])

    m = {'version': args.version, 'kind': 'gbdt', 'features': FEATURES, 'target': 'delta', 'horizon_minutes': 10,
         'init': float(g.init_.predict(Xtr[:1])[0]) if hasattr(g.init_, 'predict') else float(np.mean(ytr)),
         'lr': args.lr, 'trees': export_trees(g)}
    # prove the JSON evaluator reproduces sklearn exactly
    js = base + predict_json(m, Xte)
    assert np.max(np.abs(js - pred)) < 1e-5, 'export mismatch'
    rm = lambda a: float(np.sqrt(mean_squared_error(y, a)))
    m.update({'trained_at': datetime.now(timezone.utc).isoformat(), 'data_source': args.source,
              'training_pairs': len(train), 'validation_pairs': len(test),
              'mae': float(mean_absolute_error(y, pred)), 'rmse': rm(pred),
              'baseline_mae': float(mean_absolute_error(y, base)), 'baseline_rmse': rm(base),
              'mlr_mae': float(mean_absolute_error(y, pmlr)), 'mlr_rmse': rm(pmlr),
              'feature_importance': dict(zip(FEATURES, [round(float(x), 4) for x in g.feature_importances_]))})
    m['beats_baseline'] = m['mae'] < m['baseline_mae']
    m['beats_mlr'] = m['mae'] < m['mlr_mae']
    out = pathlib.Path(args.output); out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(m), encoding='utf-8')
    man = out.parent / 'manifest.json'   # tell the twin / Flutter which model file to load
    if out.parent.name == 'models':
        man.write_text(json.dumps({'gbdt': out.name, 'version': m['version'], 'trained_at': m['trained_at']}, indent=2), encoding='utf-8')
    print(json.dumps({k: v for k, v in m.items() if k != 'trees'}, indent=2))
    print(f'\nWrote {out} ({len(m["trees"])} trees). The twin loads it automatically from web/engineering/models/gbdt_model.json.')
    print('VERDICT:', 'GBDT beats both the no-change baseline and the MLR – worth using.' if m['beats_baseline'] and m['beats_mlr']
          else 'GBDT does NOT beat both baselines on the hold-out. The ensemble will down-weight it automatically; report this honestly.')


if __name__ == '__main__':
    main()
