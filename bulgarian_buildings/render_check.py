import sys, json
sys.path.insert(0, '/workspace/bg-blueprints/converter')
from nag_to_building import *
import matplotlib; matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.patches import Polygon as MP
pdf, js, out = sys.argv[1:4]
b = json.load(open(js))
doc = pymupdf.open(pdf)
fig, axs = plt.subplots(1, 2, figsize=(30, 11))
for ax, (pn, li, title) in zip(axs, [(15, 0, 'Floor 1 (ground, +0.00) - source 26-A2.02'), (16, 3, 'Typical floor (floor 4, +8.40) - source 26-A2.03')]):
    page = Page(doc, pn)
    src = page.lines(lambda d: layer_tail(d) in ('A-Wall','STENI','A-Tptn','A-Door','A-Glaz','A-Glaz-Sill','A-Sect-Glaz','A-Strs','A-Visible','A-Visibl-new','A-Cons','A-Sanitary'))
    for l in src:
        x, y = l.xy; ax.plot(x, y, '-', color='#e07070', lw=0.5, zorder=1)
    a = b['apartments'][li]; e = li * STOREY
    for p in a['floors']:
        ax.add_patch(MP(p[0], closed=True, fc='#f3efe6', ec='none', zorder=0))
    for p in a['walls']:
        if abs(p[1] - e) < 1e-3 and p[2] > 2:
            ax.add_patch(MP(p[0], closed=True, fc='#222', ec='#222', lw=0.3, alpha=0.75, zorder=2))
        else:
            ax.add_patch(MP(p[0], closed=True, fc='#888', ec='none', alpha=0.6, zorder=2))
    for p in a['windows']:
        ax.add_patch(MP(p[0], closed=True, fc='#1e90ff', ec='#1e90ff', lw=1.5, zorder=3))
    for p in a['doors']:
        ax.add_patch(MP(p[0], closed=True, fc='#ff8c00', ec='#ff8c00', lw=2, zorder=3))
    for p in a['elevators']:
        ax.add_patch(MP(p[0], closed=True, fc='#8a2be2', ec='k', alpha=0.5, zorder=3))
    for s in a['stairs']:
        ax.add_patch(MP(s['outline'], closed=True, fc='#2e8b57', ec='k', alpha=0.45, zorder=3))
        lo = s['low']; hi = s['high']
        ax.annotate('', xy=((hi[0][0]+hi[1][0])/2, (hi[0][1]+hi[1][1])/2), xytext=((lo[0][0]+lo[1][0])/2, (lo[0][1]+lo[1][1])/2), arrowprops=dict(arrowstyle='->', lw=2, color='darkgreen'), zorder=4)
    for p in a['floors']:
        for h in p[3]:
            ax.add_patch(MP(h, closed=True, fc='none', ec='green', ls='--', lw=1.2, zorder=4))
    if li == 0:
        ent = plan_floor(page, True)['entrance']
        x, y = ent.xy; ax.plot(x, y, '-', color='red', lw=6, zorder=5)
        ax.text(sum(x)/2, y[0]-0.6, 'EXIT (entrance door)', color='red', ha='center', fontsize=13, weight='bold')
    X, Y = axes_m(page)
    for i, xv in enumerate(X): ax.axvline(xv, color='#99c', lw=0.4, ls=':'); ax.text(xv, Y[0]-1.6, str(i+1), ha='center', color='#559')
    for n, yv in zip('ДГВБА', Y): ax.axhline(yv, color='#99c', lw=0.4, ls=':'); ax.text(X[0]-1.3, yv, n, va='center', color='#559')
    ax.set_xlim(X[0]-2, X[-1]+1.5); ax.set_ylim(Y[-1]+1.5, Y[0]-2.2); ax.set_aspect('equal')
    ax.set_xlabel('x (m)'); ax.set_ylabel('y (m)  [north up]'); ax.grid(alpha=0.25)
    ax.set_title(title + '  |  walls %d, doors %d, windows %d' % (len(a['walls']), len(a['doors']), len(a['windows'])), fontsize=13)
from matplotlib.lines import Line2D
h = [Line2D([0],[0],color='#e07070',lw=1), MP([[0,0]],fc='#222'), MP([[0,0]],fc='#888'), Line2D([0],[0],color='#ff8c00',lw=4), Line2D([0],[0],color='#1e90ff',lw=4), MP([[0,0]],fc='#2e8b57',alpha=.45), Line2D([0],[0],color='green',ls='--'), Line2D([0],[0],color='red',lw=5)]
fig.legend(h, ['source PDF linework (A-Wall/Door/Glaz/Strs layers)', 'converted wall (full height)', 'sill / lintel', 'door', 'window', 'stair flight (arrow = up)', 'slab opening for stair', 'exterior exit'], loc='lower center', ncol=8, fontsize=12)
fig.suptitle('NAG type project 26-1113 (Bs-69-Sf panel block, 9 storeys) -> WiFi_Simulation building JSON, 1:100 scale checked against the 3.60/5.10/1.20 m axis grid', fontsize=15)
plt.tight_layout(rect=(0, 0.04, 1, 0.96)); plt.savefig(out, dpi=int(sys.argv[4]) if len(sys.argv)>4 else 80)
