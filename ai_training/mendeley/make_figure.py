import sys, json, numpy as np, pandas as pd, matplotlib
matplotlib.use('Agg'); import matplotlib.pyplot as plt
raw, mjson, outpng, outstats = sys.argv[1:5]
df = pd.read_pickle(raw); df['t'] = pd.to_datetime(df.Date)
df['tilt'] = np.hypot(df['Rotation X'], df['Rotation Y']); df = df[df.tilt < 45]
later = df[['t','tilt','Name']].rename(columns={'t':'tf','tilt':'y'}).sort_values('tf')
df['tt'] = df.t + pd.Timedelta(minutes=10)
P = pd.merge_asof(df.sort_values('tt'), later, left_on='tt', right_on='tf', by='Name', direction='forward', tolerance=pd.Timedelta(seconds=90)).dropna(subset=['y'])
P['d'] = (P.y - P.tilt).abs(); Pc = P[P.d <= 3]
q = Pc.d.quantile([.5, .95, .99, .999]).round(3).to_dict()
m = json.load(open(mjson))
stats = {'pairs': int(len(Pc)), 'abs_change_quantiles_deg': q, 'mounting_offset_median_deg': df.groupby('Name').tilt.median().round(2).to_dict(),
         'mean_abs_change_rain_vs_dry': [round(Pc[Pc.Raindrop > 0].d.mean(), 3), round(Pc[Pc.Raindrop == 0].d.mean(), 3)],
         'mae': m['mae'], 'baseline_mae': m['baseline_mae'], 'loo_mae': m['loo_mae'], 'loo_baseline_mae': m['loo_baseline_mae']}
json.dump(stats, open(outstats, 'w'), indent=2, default=float)
INK, MUTE, GRID = '#191919', '#666666', '#e6e6e6'; C1, C2 = '#257de0', '#f47230'
plt.rcParams.update({'font.size': 10, 'axes.edgecolor': '#bbbbbb', 'axes.labelcolor': INK, 'xtick.color': MUTE, 'ytick.color': MUTE, 'axes.spines.top': False, 'axes.spines.right': False})
fig, ax = plt.subplots(1, 3, figsize=(15, 4.6), gridspec_kw={'width_ratios': [1.6, 1, 0.9]})
a = ax[0]
for (n, g), c in zip(df.groupby('Name'), [C1, C2]):
    g = g[g.tilt < 9].set_index('t').tilt.resample('30min').median()   # drop setup glitches for display
    a.plot(g.index, g.values, color=c, lw=2, label=n)
a.axhspan(3, 5, color='#f2a600', alpha=.08, lw=0); a.axhline(5, color='#ec4647', lw=1, ls='--')
a.text(df.t.min(), 3.15, ' SmartSlope thresholds: 3–5° WARNING band, 5° HIGH RISK (dashed)', color=MUTE, fontsize=8.5, va='bottom')
a.set_title('A. Tilt over 33 days (30-min median)', loc='left', color=INK, fontweight='bold')
a.set_ylabel('Tilt from vertical (°)'); a.set_ylim(0, 8.5); a.grid(axis='y', color=GRID); a.legend(frameon=False, loc='lower right', ncol=2)
a.annotate('step after data gap:\nsensor re-installed,\nnot slope movement', xy=(pd.Timestamp('2025-03-31 18:00'), 7.45), xytext=(pd.Timestamp('2025-03-19'), 7.55), fontsize=8.5, color=MUTE, arrowprops=dict(arrowstyle='->', color=MUTE))
a.tick_params(axis='x', labelrotation=0); a.xaxis.set_major_formatter(matplotlib.dates.DateFormatter('%d %b'))
b = ax[1]
b.hist(Pc.d.clip(upper=0.6), bins=np.arange(0, 0.62, 0.02), color=C1, edgecolor='white', linewidth=1)
b.axvline(q[.99], color=INK, lw=1.2, ls='--'); b.text(q[.99] + .01, b.get_ylim()[1] * .85, f'99% of changes\n≤ {q[.99]:.2f}°', fontsize=8.5, color=INK)
b.set_title('B. Size of 10-minute tilt change', loc='left', color=INK, fontweight='bold'); b.set_xlabel('|tilt(t+10) − tilt(t)| (°), clipped at 0.6'); b.set_ylabel('Pairs'); b.grid(axis='y', color=GRID)
c = ax[2]
labels = ['Hold-out\n(last 20%)', 'Cross-validation\n(5 folds)']; x = np.arange(2); w = .36
base = [m['baseline_mae'], m['loo_baseline_mae']]; mlr = [m['mae'], m['loo_mae']]
c.bar(x - w/2 - .01, base, w, color='#9c9c9c', label='No-change baseline'); c.bar(x + w/2 + .01, mlr, w, color=C1, label='MLR (trained)')
for i in range(2):
    c.text(x[i] - w/2 - .01, base[i] + .002, f'{base[i]:.3f}', ha='center', fontsize=8.5, color=INK); c.text(x[i] + w/2 + .01, mlr[i] + .002, f'{mlr[i]:.3f}', ha='center', fontsize=8.5, color=INK)
c.set_xticks(x, labels); c.set_ylabel('Mean absolute error (°)'); c.set_ylim(0, max(base + mlr) * 1.3); c.grid(axis='y', color=GRID); c.legend(frameon=False, fontsize=8.5, loc='upper left')
c.set_title('C. Forecast error, 10 min ahead', loc='left', color=INK, fontweight='bold')
fig.suptitle('External training data: Pukrongta et al. 2025, Mendeley Data doi:10.17632/9w43sg73bt.1 (CC BY 4.0) · 2 field nodes, 13 Mar – 15 Apr 2025, '
             f'{len(Pc):,} ten-minute pairs', x=.01, ha='left', fontsize=9.5, color=MUTE)
fig.tight_layout(rect=(0, 0, 1, .95)); fig.savefig(outpng, dpi=160); print(json.dumps(stats, indent=1, default=float))
