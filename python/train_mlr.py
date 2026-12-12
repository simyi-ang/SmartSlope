#!/usr/bin/env python3
"""SmartSlope: train a real 10-minute tilt MLR using completed experiments.

Two input formats:
  1. Experiment runs (default), one row per completed run:
       started_at,soil_pct,rain_pct,tilt_t0_deg,vib_last_60s,actual_t10_deg
  2. --timeseries: continuous sensor logs (yours from slope_readings, or a dataset
     collected by someone else). Pairs are built automatically: each reading is
     matched with the reading 10 minutes later (within +60 s).
       created_at,soil_pct,rain_pct,tilt_deg,vib_last_60s
     Use --rename "their_col=soil_pct,..." if the other dataset uses different names.

Always state the data origin with --source (it is stored with the model), and
use --eval-csv with your own experiment runs to check how well a model trained
on someone else's data transfers to YOUR slope.

Important: chronological hold-out test data, not pseudo-random rows from same run.
No demonstration/synthetic values are accepted as evidence of real-world prediction.
Requires: python -m pip install pandas numpy scikit-learn
"""
import argparse, json, pathlib, re
from datetime import datetime, timezone
import numpy as np
import pandas as pd
from sklearn.linear_model import LinearRegression
from sklearn.metrics import mean_absolute_error, mean_squared_error
from sklearn.model_selection import LeaveOneOut, KFold, cross_val_predict

FEATURES = ['soil_pct', 'rain_pct', 'tilt_t0_deg', 'vib_last_60s']
TARGET = 'actual_t10_deg'


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('csv', help='Real, completed experiment-run CSV')
    p.add_argument('--version', default='mlr-controlled-v1')
    p.add_argument('--output', default='mlr_model.json')
    p.add_argument('--source', default='SmartSlope controlled experiments',
                   help='Where the training data came from (shown in the app and report)')
    p.add_argument('--timeseries', action='store_true', help='Input is a continuous reading log; build t / t+10 pairs')
    p.add_argument('--rename', default='', help='Column mapping, e.g. "moisture=soil_pct,angle=tilt_deg"')
    p.add_argument('--eval-csv', help='Your own completed experiment runs, to test transfer to your slope')
    p.add_argument('--fill', default='', help='Constant for a column the other dataset lacks, e.g. "rain_pct=0"'
                   ' (its coefficient then comes out as 0, so that sensor is ignored by the model)')
    p.add_argument('--sheet', default=0, help='Excel sheet name/index when the input is .xlsx')
    p.add_argument('--absolute', action='store_true',
                   help='Fit absolute tilt directly (old behaviour). Default fits the CHANGE in tilt over 10 min, '
                        'which is robust to sensor mounting offsets and re-installation jumps')
    p.add_argument('--max-change', type=float,
                   help='Drop pairs whose 10-min tilt change exceeds this (sensor glitches / re-installation). '
                        'Do NOT use on your own slope tests where real movement can be large')
    p.add_argument('--group', help='Column identifying each device/node, so pairs never mix two nodes')
    p.add_argument('--tilt-from-xy', help='Build tilt_deg = sqrt(X^2 + Y^2) from two angle columns, e.g. "Rotation X,Rotation Y"')
    args = p.parse_args()
    if not re.fullmatch(r'[a-zA-Z0-9._-]{1,70}', args.version):
        p.error('Version must use letters, numbers, _, . or -')
    if args.csv.lower().endswith(('.xlsx', '.xls')):
        df = pd.read_excel(args.csv, sheet_name=int(args.sheet) if str(args.sheet).isdigit() else args.sheet)  # needs: pip install openpyxl
    else:
        df = pd.read_csv(args.csv)
    if args.rename:
        df = df.rename(columns=dict(kv.split('=', 1) for kv in args.rename.split(',') if '=' in kv))
    if args.tilt_from_xy:
        cx, cy = [c.strip() for c in args.tilt_from_xy.split(',')]
        df['tilt_deg'] = np.hypot(pd.to_numeric(df[cx], errors='coerce'), pd.to_numeric(df[cy], errors='coerce'))
    for kv in filter(None, args.fill.split(',')):
        col, val = kv.split('=', 1); df[col.strip()] = float(val)
        print(f'NOTE: {col.strip()} not in the dataset; filled with {val}. Report this limitation.')
    if args.timeseries:
        df = pairs_from_timeseries(df, p, args.group)
        print(f'Built {len(df)} t / t+10 pairs from the time series.')
    required = FEATURES + [TARGET, 'started_at']
    missing = sorted(set(required) - set(df.columns))
    if missing: p.error('CSV is missing: ' + ', '.join(missing))
    df['started_at'] = pd.to_datetime(df['started_at'], errors='coerce', utc=True)
    for c in FEATURES + [TARGET]: df[c] = pd.to_numeric(df[c], errors='coerce')
    df = df.dropna(subset=required).sort_values('started_at')
    # Validation checks: values within reasonable prototype ranges, not physical calibration.
    df = df[(df.soil_pct.between(0,100)) & (df.rain_pct.between(0,100)) &
            (df.tilt_t0_deg.between(-90,90)) & (df.actual_t10_deg.between(-90,90)) &
            (df.vib_last_60s >= 0)]
    if args.max_change is not None:
        before = len(df); df = df[(df[TARGET] - df['tilt_t0_deg']).abs() <= args.max_change]
        print(f'Removed {before - len(df)} pairs with a 10-min change above {args.max_change} deg (glitches).')
    if len(df) < 20: p.error('Need >=20 valid samples with t+10 targets; found %s' % len(df))
    cut = int(len(df) * .8)
    train, test = df.iloc[:cut], df.iloc[cut:]
    # Default: learn the 10-minute CHANGE in tilt (target - tilt_t0). Final formula is still
    # tilt_t10 = b0 + b_soil*soil + b_rain*rain + (1 + b_tilt)*tilt + b_vib*vib, so the app is unchanged.
    offset = (lambda d: 0.0) if args.absolute else (lambda d: d['tilt_t0_deg'])
    fit_cols = FEATURES if args.absolute else [f for f in FEATURES if f != 'tilt_t0_deg']  # tilt coefficient fixed at 1
    model = LinearRegression().fit(train[fit_cols], train[TARGET] - offset(train))
    pred = model.predict(test[fit_cols]) + offset(test); y = test[TARGET].to_numpy()
    baseline = test['tilt_t0_deg'].to_numpy()
    metrics = {
        'mae': float(mean_absolute_error(y,pred)),
        'rmse': float(np.sqrt(mean_squared_error(y,pred))),
        'baseline_mae': float(mean_absolute_error(y,baseline)),
        'baseline_rmse': float(np.sqrt(mean_squared_error(y,baseline))),
    }
    # Small datasets: a 20% hold-out may be only 4 runs, so also report
    # leave-one-run-out cross-validation over ALL runs (each run predicted by a
    # model that never saw it). Report both in the presentation.
    cv = LeaveOneOut() if len(df) <= 200 else KFold(5, shuffle=False)   # large logs: 5 time-ordered folds
    loo_pred = cross_val_predict(LinearRegression(), df[fit_cols], df[TARGET] - offset(df), cv=cv) + offset(df)
    metrics.update({
        'loo_mae': float(mean_absolute_error(df[TARGET], loo_pred)),
        'loo_rmse': float(np.sqrt(mean_squared_error(df[TARGET], loo_pred))),
        'loo_baseline_mae': float(mean_absolute_error(df[TARGET], df['tilt_t0_deg'])),
    })
    beats = metrics['mae'] < metrics['baseline_mae'] and metrics['loo_mae'] < metrics['loo_baseline_mae']
    results = {
        'version': args.version,
        'device_id': 'smartslope-01',
        'trained_at': datetime.now(timezone.utc).isoformat(),
        'features': FEATURES,
        'target': TARGET,
        'horizon_minutes': 10,
        'training_samples': len(train), 'validation_samples': len(test),
        'intercept': float(model.intercept_),
        'coefficients': {name: (float(dict(zip(fit_cols, model.coef_)).get(name, 0.0))
                                + (1.0 if name == 'tilt_t0_deg' and not args.absolute else 0.0)) for name in FEATURES},
        'formulation': 'absolute tilt' if args.absolute else 'change in tilt (persistence + learned drift)',
        **metrics,
        'beats_no_change_baseline': bool(beats),
        'data_source': args.source,
        'transfer_eval': None,
        'notes': f'Trained on: {args.source}. Chronological hold-out; miniature slope prototype; not field validated.'
    }
    model._ss_coef = results['coefficients']
    if args.eval_csv: results['transfer_eval'] = transfer_eval(model, args.eval_csv, p)
    out = pathlib.Path(args.output); out.write_text(json.dumps(results,indent=2),encoding='utf-8')
    print(json.dumps(results,indent=2))
    q = lambda s: "'" + s.replace("'", "''") + "'"
    c = results['coefficients']
    sql = f"""-- Review before running; this creates INACTIVE model coefficients.
-- Only promote after validation. Example activation is deliberately omitted.
INSERT INTO public.mlr_models
(device_id,version,intercept,coef_soil,coef_rain,coef_tilt,coef_vibration,
 mae,rmse,baseline_mae,baseline_rmse,training_samples,validation_samples,active,notes)
VALUES('smartslope-01',{q(args.version)},
{results['intercept']:.16g},{c['soil_pct']:.16g},{c['rain_pct']:.16g},
{c['tilt_t0_deg']:.16g},{c['vib_last_60s']:.16g},
{metrics['mae']:.16g},{metrics['rmse']:.16g},{metrics['baseline_mae']:.16g},
{metrics['baseline_rmse']:.16g},{len(train)},{len(test)},FALSE,
{q(('Source: ' + args.source + '. Chronological holdout; prototype only')[:500])})
ON CONFLICT(device_id,version) DO UPDATE SET
intercept=EXCLUDED.intercept,coef_soil=EXCLUDED.coef_soil,
coef_rain=EXCLUDED.coef_rain,coef_tilt=EXCLUDED.coef_tilt,
coef_vibration=EXCLUDED.coef_vibration,mae=EXCLUDED.mae,rmse=EXCLUDED.rmse,
baseline_mae=EXCLUDED.baseline_mae,baseline_rmse=EXCLUDED.baseline_rmse,
training_samples=EXCLUDED.training_samples,validation_samples=EXCLUDED.validation_samples;
"""
    sqlpath = out.with_suffix('.sql'); sqlpath.write_text(sql,encoding='utf-8')
    print(f'\nWrote {out} and {sqlpath}. Review the model before marking active in Supabase.')
    if beats:
        print('VERDICT: the MLR beats the no-change baseline on hold-out AND leave-one-out. It is worth activating.')
    else:
        print('VERDICT: the MLR does NOT beat simply assuming tilt stays the same. Do not activate it; '
              'collect more varied runs (dry, wet, vibration, combined) and report this honestly.')

def pairs_from_timeseries(df, p, group=None):
    need = ['created_at', 'soil_pct', 'rain_pct', 'tilt_deg', 'vib_last_60s']
    missing = sorted(set(need) - set(df.columns))
    if missing: p.error('Time series is missing: ' + ', '.join(missing) + ' (use --rename)')
    df = df.copy()
    df['created_at'] = pd.to_datetime(df['created_at'], errors='coerce', utc=True)
    for c in need[1:]: df[c] = pd.to_numeric(df[c], errors='coerce')
    df = df.dropna(subset=need).reset_index(drop=True)
    keep = [group] if group else []
    later = df[['created_at', 'tilt_deg'] + keep].rename(columns={'created_at': 't_future', 'tilt_deg': 'actual_t10_deg'})
    later = later.sort_values('t_future')
    df['t_target'] = df['created_at'] + pd.Timedelta(minutes=10)
    df = df.sort_values('t_target')
    out = pd.merge_asof(df, later, left_on='t_target', right_on='t_future', by=group, direction='forward',
                        tolerance=pd.Timedelta(seconds=90))
    out = out.sort_values('created_at')
    out = out.dropna(subset=['actual_t10_deg'])
    out = out.rename(columns={'created_at': 'started_at', 'tilt_deg': 'tilt_t0_deg'})
    return out[['started_at'] + FEATURES + [TARGET]]


def transfer_eval(model, path, p):
    """How well does this model predict YOUR own experiment runs?"""
    own = pd.read_csv(path)
    missing = sorted(set(FEATURES + [TARGET]) - set(own.columns))
    if missing: p.error('--eval-csv is missing: ' + ', '.join(missing))
    for c in FEATURES + [TARGET]: own[c] = pd.to_numeric(own[c], errors='coerce')
    own = own.dropna(subset=FEATURES + [TARGET])
    if own.empty: return None
    c = model._ss_coef
    pred = model.intercept_ + sum(c[f] * own[f] for f in FEATURES)
    res = {'runs': int(len(own)),
           'mae': float(mean_absolute_error(own[TARGET], pred)),
           'baseline_mae': float(mean_absolute_error(own[TARGET], own['tilt_t0_deg']))}
    print(f"Transfer check on YOUR {res['runs']} runs: MAE {res['mae']:.3f} vs no-change {res['baseline_mae']:.3f}")
    return res


if __name__ == '__main__': main()
